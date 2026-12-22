import Foundation

/// How an MCP server process reaches the process that owns the machines.
///
/// `codex-remote mcp serve` is started by the agent, so it is never the menu bar app, and the
/// app keeps the machine list in memory and writes it back on its own schedule. A change made
/// beside it was therefore lost, and a machine an agent created could vanish from the list
/// while still billing. So the app listens on a socket in Codex Remote's own directory, and
/// tool calls are carried out there.
///
/// One connection carries one call: a line of JSON each way.
enum ControlSocket {
    static var defaultPath: String {
        Paths.codexRemoteHome.appendingPathComponent("control.sock").path
    }

    static let maximumMessage = 16 * 1024 * 1024

    /// nil when the path is too long for a Unix socket address, which holds 103 bytes.
    static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }

    static func open() -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return -1 }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        prepare(descriptor)
        return descriptor
    }

    /// Without this, writing to a peer that has gone away kills the whole app.
    static func prepare(_ descriptor: Int32) {
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func withAddress<R>(_ address: sockaddr_un,
                               _ body: (UnsafePointer<sockaddr>, socklen_t) -> R) -> R {
        var address = address
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    static func write(_ object: [String: Any], to descriptor: Int32) -> Bool {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return false }
        data.append(0x0A)
        return data.withUnsafeBytes { buffer in
            var sent = 0
            while sent < buffer.count {
                let count = Darwin.write(descriptor, buffer.baseAddress! + sent, buffer.count - sent)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
    }

    /// One newline-terminated object, or nil if the peer left before finishing it.
    static func read(from descriptor: Int32) -> [String: Any]? {
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
        while data.last != 0x0A {
            let count = Darwin.read(descriptor, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0, data.count + count <= maximumMessage else { return nil }
            data.append(contentsOf: chunk[0..<count])
        }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

/// The app's end. Only the process holding the runtime lock may start one, which is what
/// makes it safe to replace a socket left behind by a crash.
public final class ControlServer: @unchecked Sendable {
    public typealias Handler = @Sendable (String, [String: Any]) async -> (text: String, isError: Bool)

    private let path: String
    private let handler: Handler
    private var listener: DispatchSourceRead?

    init(path: String, handler: @escaping Handler) {
        self.path = path
        self.handler = handler
    }

    /// Permissions are read on every call, so the switches in Settings take effect at once
    /// rather than the next time the agent restarts its MCP server.
    public convenience init(manager: MachineManager) {
        self.init(path: ControlSocket.defaultPath) { tool, arguments in
            await MCPServer(manager: manager, permissions: .init(manager.settings))
                .call(tool, arguments: arguments)
        }
    }

    @discardableResult
    public func start() -> Bool {
        guard let address = ControlSocket.address(path) else {
            Log.shared.warn("control", "\(path) is too long for a socket; agents cannot reach this app.")
            return false
        }
        let descriptor = ControlSocket.open()
        guard descriptor >= 0 else { return false }
        unlink(path)
        guard ControlSocket.withAddress(address, { bind(descriptor, $0, $1) }) == 0,
              chmod(path, 0o600) == 0, listen(descriptor, 16) == 0 else {
            Log.shared.warn("control", "Could not listen on \(path): \(String(cString: strerror(errno)))")
            close(descriptor)
            return false
        }
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .global(qos: .utility))
        source.setEventHandler { [handler] in
            let connection = accept(descriptor, nil, nil)
            guard connection >= 0 else { return }
            DispatchQueue.global(qos: .userInitiated).async { Self.serve(connection, handler) }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        listener = source
        return true
    }

    public func stop() {
        guard let listener else { return }
        listener.cancel()
        self.listener = nil
        unlink(path)
    }

    private static func serve(_ connection: Int32, _ handler: @escaping Handler) {
        ControlSocket.prepare(connection)
        _ = fcntl(connection, F_SETFD, FD_CLOEXEC)
        _ = fcntl(connection, F_SETFL, 0)   // Accepted sockets inherit O_NONBLOCK.
        var timeout = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(connection, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var user = uid_t(), group = gid_t()
        guard getpeereid(connection, &user, &group) == 0, user == getuid(),
              let request = ControlSocket.read(from: connection),
              let tool = request["tool"] as? String else {
            close(connection)
            return
        }
        let arguments = request["arguments"] as? [String: Any] ?? [:]
        Task {
            let outcome = await handler(tool, arguments)
            _ = ControlSocket.write(["text": outcome.text, "isError": outcome.isError], to: connection)
            close(connection)
        }
    }
}

/// The MCP server's end.
enum ControlClient {
    enum Outcome: Sendable {
        case replied(text: String, isError: Bool)
        /// Nothing is listening. The call was not delivered, so it is safe to do it here.
        case unreachable
        /// It went away after the call was sent, so the call may or may not have happened.
        case lost
    }

    static func call(_ tool: String, arguments: [String: Any], path: String) async -> Outcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: exchange(["tool": tool, "arguments": arguments], path))
            }
        }
    }

    private static func exchange(_ request: [String: Any], _ path: String) -> Outcome {
        guard let address = ControlSocket.address(path) else { return .unreachable }
        let descriptor = ControlSocket.open()
        guard descriptor >= 0 else { return .unreachable }
        defer { close(descriptor) }
        guard ControlSocket.withAddress(address, { connect(descriptor, $0, $1) }) == 0 else { return .unreachable }
        guard ControlSocket.write(request, to: descriptor),
              let reply = ControlSocket.read(from: descriptor),
              let text = reply["text"] as? String, let isError = reply["isError"] as? Bool else { return .lost }
        return .replied(text: text, isError: isError)
    }
}

/// Decides where each tool call runs: in the app when it is open, otherwise here.
public actor MCPRouter {
    private let socketPath: String
    /// Set while this process owns the runtime, which is only as long as a change takes.
    /// Holding it longer would make an app opened in the meantime read-only.
    private var owner: MachineManager?
    private var callsInFlight = 0

    /// Tools that edit the machine list. The rest only talk to a machine or a provider, and
    /// can run beside any owner.
    static let toolsNeedingOwnership: Set<String> = [
        "create_machine", "set_power", "repair_machine", "destroy_machine",
    ]

    public init() { socketPath = ControlSocket.defaultPath }
    init(socketPath: String) { self.socketPath = socketPath }

    public func call(_ tool: String, arguments: [String: Any]) async -> (text: String, isError: Bool) {
        if owner == nil {
            switch await ControlClient.call(tool, arguments: arguments, path: socketPath) {
            case .replied(let text, let isError):
                return (text, isError)
            case .lost:
                return ("Codex Remote closed before `\(tool)` answered, so it may or may not have happened. "
                        + "Check with list_machines before trying again: repeating create_machine can make a second server.", true)
            case .unreachable:
                break
            }
        }

        // Loaded afresh, so this sees whatever another process saved since the last call.
        let manager = owner ?? MachineManager()
        let permissions = MCPServer.Permissions(manager.settings)
        let level = MCPServer.tools().first { $0.name == tool }?.level
        let permitted = level.map(permissions.permits) ?? false

        if owner == nil, permitted, Self.toolsNeedingOwnership.contains(tool) {
            guard manager.start(as: "Codex Remote MCP server") else {
                let holder = manager.runtimeOwner.map { "\($0.name) (pid \($0.pid))" } ?? "Another Codex Remote process"
                return ("\(holder) is managing the machines and cannot take this call, so nothing was changed. "
                        + "If that is the menu bar app, it needs quitting and reopening on this version; "
                        + "if it is a command, wait for it to finish.", true)
            }
            owner = manager
            Task { await self.releaseWhenIdle() }
        }
        callsInFlight += 1
        defer { callsInFlight -= 1 }
        return await MCPServer(manager: manager, permissions: permissions).call(tool, arguments: arguments)
    }

    private func releaseWhenIdle() async {
        // Slept first: the call that took ownership has not started yet.
        repeat { try? await Task.sleep(nanoseconds: 500_000_000) } while callsInFlight > 0 || owner?.isBusy == true
        owner?.shutdown()
        owner = nil
    }

    /// Waits for setup this process is running, so an agent disconnecting does not leave a
    /// half-built server behind.
    public func drain() async {
        while owner != nil { try? await Task.sleep(nanoseconds: 200_000_000) }
    }
}
