import Foundation

/// A `flock` held across an async operation, for work that must happen in one place at a
/// time across the app, the CLI and the MCP server. Released by the kernel if the holder dies.
enum FileLock {
    static func withLock<T: Sendable>(at url: URL, timeout: TimeInterval = 60,
                                      _ body: @Sendable () async throws -> T) async throws -> T {
        let descriptor = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        defer { close(descriptor) }

        // Polled, because a blocking flock would tie up a thread the holder may need.
        let deadline = Date().addingTimeInterval(timeout)
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            guard Date() < deadline else {
                throw ProviderError.timeout("another Codex Remote process is holding \(url.lastPathComponent)")
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        defer { flock(descriptor, LOCK_UN) }
        return try await body()
    }
}
