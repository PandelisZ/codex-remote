import Foundation

/// What boat hands back from a sign-in. Kept as one keychain item, because the refresh token
/// changes on every use and half an update would lose the connection.
struct BoatTokens: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date

    init(accessToken: String, refreshToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    init(secret: Secret) throws {
        self = try JSONDecoder().decode(BoatTokens.self, from: Data(secret.raw.utf8))
    }

    func secret() throws -> Secret {
        Secret(String(decoding: try JSONEncoder().encode(self), as: UTF8.self))
    }
}

public enum BoatError: LocalizedError {
    case signInExpired
    case missingScopes([String])
    case oauth(String)

    public var errorDescription: String? {
        switch self {
        case .signInExpired:
            return "boat has disconnected Codex Remote from this account. Sign in again in "
                + "Codex Remote → Settings → Providers, or run `codex-remote account signin <label>`."
        case .missingScopes(let scopes):
            return "Codex Remote needs every permission it asks boat for, and these were left out: "
                + "\(scopes.joined(separator: ", ")). Sign in again and leave them ticked."
        case .oauth(let detail):
            return "boat refused the sign-in: \(detail)"
        }
    }
}

/// "Sign in with boat": https://docs.boat.dev/oauth-apps
///
/// Codex Remote is registered as an app on a device, so it is a public client. The id below
/// identifies it and is not a secret; PKCE is what protects the exchange.
struct BoatOAuth: Sendable {
    static let clientID = "boatapp_SaOR2BrhZuyaZ8Y4CDmZ0Nmv"
    static let issuer = "https://boat.dev"
    static let callbackPath = "/callback"

    /// The smallest set that can build, reach, pause and delete a machine. `delete-own` means
    /// Codex Remote cannot touch sandboxes it did not create.
    static let scopes = ["account.read", "sandbox.create", "sandbox.read", "sandbox.stop",
                         "sandbox.resume", "sandbox.delete-own", "ssh"]

    /// Asked for but not insisted on: without them every machine is set up from scratch.
    /// Logins made before snapshots existed do not have them.
    static let optionalScopes = ["snapshot.read", "snapshot.write"]

    private static let endpoint = URL(string: "https://boat.dev/api/boat/oauth2")!
    let session: URLSession

    init(session: URLSession = .shared) { self.session = session }

    /// Runs the whole browser sign-in and returns the tokens it ends with.
    func signIn(open: @Sendable (URL) -> Void) async throws -> BoatTokens {
        let pkce = PKCE()
        let loopback = try OAuthLoopback(path: Self.callbackPath, state: pkce.state, issuer: Self.issuer)
        defer { loopback.stop() }
        // boat matches the redirect exactly but allows any port on `localhost`.
        let redirect = "http://localhost:\(try await loopback.start())\(Self.callbackPath)"
        open(Self.authorizeURL(redirect: redirect, pkce: pkce))
        let code = try await loopback.code(timeout: 600)
        return try await exchange(["grant_type": "authorization_code", "code": code,
                                   "redirect_uri": redirect, "code_verifier": pkce.verifier])
    }

    static func authorizeURL(redirect: String, pkce: PKCE) -> URL {
        var components = URLComponents(url: endpoint.appendingPathComponent("authorize"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "scope", value: (scopes + optionalScopes).joined(separator: " ")),
            URLQueryItem(name: "state", value: pkce.state),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        return components.url!
    }

    func refresh(_ tokens: BoatTokens) async throws -> BoatTokens {
        try await exchange(["grant_type": "refresh_token", "refresh_token": tokens.refreshToken])
    }

    /// Gives up Codex Remote's access. Best effort: the user can also disconnect it on boat.
    func revoke(_ tokens: BoatTokens) async {
        _ = try? await post("revoke", ["token": tokens.refreshToken])
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String
        let expires_in: Double
        let scope: String?
    }
    private struct TokenFailure: Decodable { let error: String; let error_description: String? }

    private func exchange(_ parameters: [String: String]) async throws -> BoatTokens {
        let (data, status) = try await post("token", parameters)
        guard (200..<300).contains(status) else {
            let failure = try? JSONDecoder().decode(TokenFailure.self, from: data)
            if failure?.error == "invalid_grant", parameters["grant_type"] == "refresh_token" {
                throw BoatError.signInExpired
            }
            throw BoatError.oauth(failure.map { $0.error_description ?? $0.error } ?? "HTTP \(status)")
        }
        let response: TokenResponse
        do { response = try JSONDecoder().decode(TokenResponse.self, from: data) }
        catch { throw BoatError.oauth("the token response could not be read") }

        // The person can untick any scope. A machine Codex Remote can create but not delete
        // would bill with no way to stop it from here, so it is all of them or none.
        if let scope = response.scope {
            let granted = Set(scope.split(separator: " ").map(String.init))
            let missing = Self.scopes.filter {
                !granted.contains($0) && !($0 == "sandbox.delete-own" && granted.contains("sandbox.delete"))
            }
            if !missing.isEmpty { throw BoatError.missingScopes(missing) }
        }
        return BoatTokens(accessToken: response.access_token, refreshToken: response.refresh_token,
                          expiresAt: Date().addingTimeInterval(response.expires_in))
    }

    /// Retries a lost answer, but only for a short while: boat accepts the same refresh token
    /// again for one minute, and after that treats it as stolen and drops the connection.
    private func post(_ path: String, _ parameters: [String: String]) async throws -> (Data, Int) {
        var request = URLRequest(url: Self.endpoint.appendingPathComponent(path), timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = SigV4Signer.formBody(parameters.merging(["client_id": Self.clientID]) { a, _ in a })

        let deadline = Date().addingTimeInterval(40)
        while true {
            do {
                let (data, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status < 500 || Date() >= deadline { return (data, status) }
            } catch {
                if Date() >= deadline { throw HTTPError.transport(error.localizedDescription) }
            }
            try await Task.sleep(nanoseconds: 1_500_000_000)
        }
    }
}

/// Supplies a live access token for one saved account, refreshing it when it runs out.
///
/// Each refresh token works once, and boat ends the connection if a spent one turns up again.
/// The menu bar app, the CLI and the MCP server all share the account, so a refresh happens
/// under a file lock and starts by re-reading what another process may have just stored.
struct BoatSession: Sendable {
    let credentials: CredentialStore
    let keychainAccount: String
    var oauth = BoatOAuth()
    var lockDirectory = Paths.codexRemoteHome

    /// `rejected` is a token boat has just answered 401 to, which is therefore not worth
    /// returning again whatever its expiry says.
    func accessToken(rejected: String? = nil) async throws -> String {
        if let token = try usable(rejected: rejected) { return token }
        try FileManager.default.createDirectory(at: lockDirectory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let url = lockDirectory.appendingPathComponent("\(keychainAccount).lock")

        // Unstructured on purpose. Once boat has issued a new refresh token it has to be
        // saved, even if whoever asked has been cancelled in the meantime.
        return try await Task {
            try await FileLock.withLock(at: url) {
                if let token = try usable(rejected: rejected) { return token }
                let fresh = try await oauth.refresh(try stored())
                try credentials.write(try fresh.secret(), for: keychainAccount)
                return fresh.accessToken
            }
        }.value
    }

    private func usable(rejected: String?) throws -> String? {
        let tokens = try stored()
        guard tokens.accessToken != rejected, tokens.expiresAt > Date().addingTimeInterval(120) else { return nil }
        return tokens.accessToken
    }

    private func stored() throws -> BoatTokens {
        guard let secret = try credentials.read(keychainAccount), !secret.isEmpty else {
            throw BoatError.signInExpired
        }
        return try BoatTokens(secret: secret)
    }
}
