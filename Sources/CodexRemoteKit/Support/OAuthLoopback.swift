import CryptoKit
import Foundation
import Network
import Security

/// The random halves of one OAuth authorization request (RFC 7636, S256).
struct PKCE: Sendable {
    let verifier: String
    let state: String

    init(verifier: String = PKCE.random(), state: String = PKCE.random()) {
        self.verifier = verifier
        self.state = state
    }

    var challenge: String {
        Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func random() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        // A predictable verifier would defeat the point of having one, so do not carry on.
        precondition(SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess)
        return base64URL(Data(bytes))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

public enum OAuthLoopbackError: LocalizedError, Equatable {
    case couldNotListen(String)
    case cancelledInBrowser
    case rejected(String)
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .couldNotListen(let detail): return "Could not wait for the browser sign-in: \(detail)"
        case .cancelledInBrowser: return "The sign-in was cancelled in the browser."
        case .rejected(let detail): return "The sign-in was refused: \(detail)"
        case .timedOut: return "Nobody finished the sign-in in the browser. Start it again."
        }
    }
}

/// Listens on this Mac's loopback interface for the one redirect that ends a browser sign-in.
///
/// Bound to loopback, so nothing off this Mac can reach it. Anything on this Mac can, which
/// is why a request without the expected `state` is answered with an error and otherwise
/// ignored: a stray page must be able neither to supply a code nor to end a real sign-in.
final class OAuthLoopback: @unchecked Sendable {
    enum Reply: Equatable {
        case code(String)
        case failure(OAuthLoopbackError)
        /// Not the redirect. Keep waiting.
        case ignore
    }

    private let path: String
    private let state: String
    private let issuer: String
    private let queue = DispatchQueue(label: "io.codexremote.oauth-loopback")
    private let listener: NWListener
    private let lock = Lock()
    private var outcome: Result<String, Error>?
    private var waiter: CheckedContinuation<String, Error>?

    init(path: String, state: String, issuer: String) throws {
        self.path = path
        self.state = state
        self.issuer = issuer
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters, on: .any)
    }

    /// Starts listening and returns the port the system picked.
    func start() async throws -> UInt16 {
        listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
        return try await withCheckedThrowingContinuation { continuation in
            // Only ever touched on `queue`, where the state handler runs.
            nonisolated(unsafe) var resumed = false
            listener.stateUpdateHandler = { [listener] state in
                guard !resumed else { return }
                switch state {
                case .ready:
                    resumed = true
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error), .waiting(let error):
                    resumed = true
                    continuation.resume(throwing: OAuthLoopbackError.couldNotListen(error.localizedDescription))
                case .cancelled:
                    resumed = true
                    continuation.resume(throwing: CancellationError())
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    /// The authorization code, once the browser brings it back.
    func code(timeout: TimeInterval) async throws -> String {
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
            self?.finish(.failure(OAuthLoopbackError.timedOut))
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                if let outcome {
                    lock.unlock()
                    continuation.resume(with: outcome)
                } else {
                    waiter = continuation
                    lock.unlock()
                }
            }
        } onCancel: {
            finish(.failure(CancellationError()))
        }
    }

    func stop() { listener.cancel() }

    private func finish(_ result: Result<String, Error>) {
        lock.lock()
        guard outcome == nil else { lock.unlock(); return }
        outcome = result
        let waiting = waiter
        waiter = nil
        lock.unlock()
        waiting?.resume(with: result)
    }

    // MARK: - HTTP

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        // A connection that never sends a request must not be held for the whole sign-in.
        queue.asyncAfter(deadline: .now() + 15) { connection.cancel() }
        receive(connection, buffered: Data())
    }

    private func receive(_ connection: NWConnection, buffered: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, done, error in
            guard let self else { connection.cancel(); return }
            let buffer = buffered + (data ?? Data())
            if let end = buffer.range(of: Data("\r\n".utf8)) {
                let line = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                self.answer(connection, Self.reply(toRequestLine: line, path: self.path,
                                                   state: self.state, issuer: self.issuer))
            } else if done || error != nil || buffer.count > 16_384 {
                connection.cancel()
            } else {
                self.receive(connection, buffered: buffer)
            }
        }
    }

    private func answer(_ connection: NWConnection, _ reply: Reply) {
        let status: String, message: String
        switch reply {
        case .code:
            (status, message) = ("200 OK", "Signed in. You can close this tab and go back to Codex Remote.")
        case .failure:
            (status, message) = ("200 OK", "The sign-in did not finish. Go back to Codex Remote to see why.")
        case .ignore:
            (status, message) = ("404 Not Found", "Nothing here.")
        }
        // Fixed text only. Nothing from the request is echoed into the page.
        let page = """
        <!doctype html><meta charset="utf-8"><meta name="color-scheme" content="light dark">\
        <title>Codex Remote</title>\
        <body style="font:17px -apple-system,sans-serif;display:grid;place-items:center;min-height:90vh">\
        <p>\(message)</p>
        """
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(page.utf8.count)\r\nCache-Control: no-store\r\n"
            + "Referrer-Policy: no-referrer\r\nConnection: close\r\n\r\n" + page
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
            connection.cancel()
            // After the page is out, so the browser is not left on a dead connection.
            switch reply {
            case .code(let code): self?.finish(.success(code))
            case .failure(let error): self?.finish(.failure(error))
            case .ignore: break
            }
        })
    }

    static func reply(toRequestLine line: String, path: String, state: String, issuer: String) -> Reply {
        let parts = line.split(separator: " ")
        guard parts.count == 3, parts[0] == "GET",
              let components = URLComponents(string: "http://localhost" + parts[1]),
              components.path == path else { return .ignore }
        var values: [String: String] = [:]
        for item in components.queryItems ?? [] { values[item.name] = item.value }

        guard values["state"] == state else { return .ignore }
        // RFC 9207: a response naming another issuer did not come from the server we asked.
        if let iss = values["iss"], iss != issuer {
            return .failure(.rejected("the answer came from \(iss), not \(issuer)"))
        }
        if let error = values["error"] {
            return .failure(error == "access_denied" ? .cancelledInBrowser
                            : .rejected(values["error_description"] ?? error))
        }
        guard let code = values["code"], !code.isEmpty else {
            return .failure(.rejected("no code came back"))
        }
        return .code(code)
    }
}
