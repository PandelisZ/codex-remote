import Foundation
import CryptoKit
import Security

/// Downloads a release, verifies it, and swaps it in.
///
/// Two halves. `stage` downloads and checks a build and leaves it in
/// `~/.codex-remote/updates`; nothing about the installed app changes. `installStaged` hands
/// the swap to a small detached script, and the caller must then quit: the script waits for
/// this process to go before it touches the bundle, and gives up if it never does.
///
/// A staged build is put in place when the user asks for a restart, or the next time the app
/// opens. Never on its own while the app is running, because quitting closes every tunnel.
///
/// What is verified: the SHA-256 from the feed, which catches a damaged download, and then
/// the code signature, which has to be this project's own Developer ID. The second is the
/// trust anchor. Whoever controls the feed and the asset still cannot sign a build.
public enum Updater {
    public enum Failure: LocalizedError {
        case downloadFailed(String)
        case hashMismatch(expected: String, got: String)
        case unpackFailed(String)
        case notSignedByUs(String)
        case wrongVersion(expected: String, got: String)
        case nothingStaged

        public var errorDescription: String? {
            switch self {
            case .downloadFailed(let detail):
                return "The download did not finish: \(detail)"
            case .hashMismatch(let expected, let got):
                return "The download does not match the checksum the feed published — expected \(expected.prefix(12))…, got \(got.prefix(12))…. Nothing was installed."
            case .unpackFailed(let detail):
                return "The download could not be unpacked: \(detail)"
            case .notSignedByUs(let detail):
                return "The download is not signed by Codex Remote's developer, so it was not installed. (\(detail))"
            case .wrongVersion(let expected, let got):
                return "The download is version \(got), not \(expected). Nothing was installed."
            case .nothingStaged:
                return "The downloaded update is no longer there. Check for updates again."
            }
        }
    }

    public enum Progress: Sendable, Equatable {
        case downloading
        case verifying
        case relaunching

        public var label: String {
            switch self {
            case .downloading: return "Downloading…"
            case .verifying: return "Checking the download…"
            case .relaunching: return "Restarting…"
            }
        }
    }

    /// Where to send someone whose copy cannot replace itself.
    public static let downloadPage = URL(string: "https://github.com/PandelisZ/codex-remote/releases/latest")!

    static var stagingDirectory: URL { Paths.codexRemoteHome.appendingPathComponent("updates", isDirectory: true) }
    static var stagedApp: URL { stagingDirectory.appendingPathComponent("CodexRemote.app", isDirectory: true) }

    // MARK: - Whether this copy can update itself

    /// False for a copy built from source, which a release should not overwrite, and for one
    /// in a folder this user cannot write to, including the read-only place macOS runs an app
    /// from when it is opened straight out of Downloads.
    public static func canReplace(_ bundle: URL = Bundle.main.bundleURL) -> Bool {
        bundle.pathExtension == "app"
            && FileManager.default.isWritableFile(atPath: bundle.deletingLastPathComponent().path)
            && (try? verifySignature(of: bundle)) != nil
    }

    // MARK: - Staging

    /// Downloads and verifies `release`, leaving it ready to install.
    public static func stage(_ release: UpdateChecker.Release,
                             session: URLSession = .shared,
                             onProgress: (@Sendable (Progress) -> Void)? = nil) async throws {
        guard let url = URL(string: release.url) else {
            throw Failure.downloadFailed("the feed's url is not a url")
        }
        onProgress?(.downloading)
        let downloaded: URL
        do {
            let (temporary, response) = try await session.download(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                try? FileManager.default.removeItem(at: temporary)
                throw Failure.downloadFailed("HTTP \(http.statusCode)")
            }
            downloaded = temporary
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.downloadFailed(error.localizedDescription)
        }
        defer { try? FileManager.default.removeItem(at: downloaded) }

        onProgress?(.verifying)
        let actual = try sha256(of: downloaded)
        guard actual.caseInsensitiveCompare(release.sha256) == .orderedSame else {
            throw Failure.hashMismatch(expected: release.sha256, got: actual)
        }

        // Unpacked beside its final place, so the last step is a rename and a half-finished
        // unpack can never be mistaken for a staged build.
        let unpacking = stagingDirectory.appendingPathComponent("unpacking-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: unpacking, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: unpacking) }

        // `ditto` rather than unzip: it preserves the bundle's symlinks, extended
        // attributes and signature, which `unzip` flattens.
        let unpack = Process()
        unpack.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unpack.arguments = ["-x", "-k", downloaded.path, unpacking.path]
        let errors = Pipe()
        unpack.standardError = errors
        try unpack.run()
        let detail = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        unpack.waitUntilExit()
        guard unpack.terminationStatus == 0 else {
            throw Failure.unpackFailed(detail.isEmpty ? "ditto exited \(unpack.terminationStatus)" : detail)
        }
        guard let app = try FileManager.default
            .contentsOfDirectory(at: unpacking, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" }) else {
            throw Failure.unpackFailed("no .app inside the download")
        }

        try verifySignature(of: app)
        // An old build is signed too. Without this, a feed could pass one off as new.
        let version = version(of: app) ?? "unknown"
        guard version == release.version else {
            throw Failure.wrongVersion(expected: release.version, got: version)
        }

        try? FileManager.default.removeItem(at: stagedApp)
        try FileManager.default.moveItem(at: app, to: stagedApp)
    }

    /// The version waiting to be installed, if there is one newer than this.
    public static func stagedVersion(newerThan current: String = CodexRemoteVersion.current) -> String? {
        guard let version = version(of: stagedApp), UpdateChecker.isNewer(version, than: current) else { return nil }
        return version
    }

    public static func discardStaged() {
        try? FileManager.default.removeItem(at: stagingDirectory)
    }

    // MARK: - Installing

    /// Starts the swap. The caller has to quit straight afterwards, or nothing is installed.
    public static func installStaged(into bundle: URL = Bundle.main.bundleURL) throws {
        guard stagedVersion() != nil else { throw Failure.nothingStaged }
        // Checked again: it may have been sitting on disk for days.
        try verifySignature(of: stagedApp)
        try swap(stagedApp, into: bundle.standardizedFileURL)
    }

    /// Called before anything else at launch. True means a swap is under way and the app must
    /// exit now; the script opens the new version.
    ///
    /// This cannot loop. The swap either moves the staged build into place or deletes it.
    public static func installStagedAtLaunch() -> Bool {
        guard FileManager.default.fileExists(atPath: stagedApp.path) else { return false }
        guard stagedVersion() != nil else {
            discardStaged()
            return false
        }
        guard canReplace() else { return false }
        do {
            try installStaged()
            return true
        } catch {
            Log.shared.warn("update", "Discarded a downloaded update: \(error.localizedDescription)")
            discardStaged()
            return false
        }
    }

    /// Hands the replacement to a detached script.
    ///
    /// The old build is kept until the new one has opened and put back if it will not, so a
    /// failed update leaves a working app rather than a missing one.
    static func swap(_ replacement: URL, into application: URL,
                     waitingFor pid: Int32 = ProcessInfo.processInfo.processIdentifier,
                     opener: String = "/usr/bin/open") throws {
        let script = FileManager.default.temporaryDirectory
            .appendingPathComponent("codex-remote-swap-\(UUID().uuidString).sh")

        let body = """
        #!/bin/bash
        set -uo pipefail
        pid=$1 new=$2 app=$3 opener=$4
        shift 4
        backup="${app}.previous"
        trap 'rm -f -- "$0"' EXIT

        # Bounded: if the running copy never quits, change nothing. The update stays where it
        # is and goes in the next time the app opens.
        for _ in $(seq 1 300); do
          kill -0 "$pid" 2>/dev/null || break
          sleep 0.1
        done
        kill -0 "$pid" 2>/dev/null && exit 0

        # -n: a second copy elsewhere on this Mac must not be brought forward instead.
        launch() { "$opener" -n "$@" -a "$app"; }

        rm -rf -- "$backup"
        if ! mv -- "$app" "$backup"; then
          rm -rf -- "$new"
          launch "$@"
          exit 1
        fi
        if mv -- "$new" "$app" && launch "$@"; then
          rm -rf -- "$backup"
          exit 0
        fi
        rm -rf -- "$new" "$app"
        mv -- "$backup" "$app"
        launch "$@"
        exit 1
        """

        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)

        // `open` starts the app with a clean environment. Without these, a copy pointed at
        // its own state would come back looking at the default one.
        let environment = ProcessInfo.processInfo.environment
        let carried = ["CODEX_REMOTE_HOME", "CODEX_HOME", "CFFIXED_USER_HOME", "CODEX_REMOTE_UPDATE_FEED"]
            .compactMap { name in environment[name].map { ["--env", "\(name)=\($0)"] } }
            .flatMap { $0 }

        let swap = Process()
        swap.executableURL = URL(fileURLWithPath: "/bin/bash")
        swap.arguments = [script.path, String(pid), replacement.path, application.path, opener] + carried
        // Detached, with no inherited handles: it has to outlive this process.
        swap.standardOutput = FileHandle.nullDevice
        swap.standardError = FileHandle.nullDevice
        swap.standardInput = FileHandle.nullDevice
        try swap.run()
    }

    // MARK: - Verifying

    /// This app, signed with this team's Developer ID. The team is read off the certificate
    /// `Scripts/notarize.sh` signs with; changing teams means shipping one release that
    /// accepts both, or installed copies will refuse everything after it.
    static let signingRequirement = """
        identifier "io.codexremote.app" and anchor apple generic \
        and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
        and certificate leaf[field.1.2.840.113635.100.6.1.13] exists \
        and certificate leaf[subject.OU] = "7UNZ734ZYN"
        """

    static func verifySignature(of app: URL, requirement text: String = signingRequirement) throws {
        func check(_ status: OSStatus) throws {
            guard status != errSecSuccess else { return }
            throw Failure.notSignedByUs(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")
        }
        var code: SecStaticCode?
        try check(SecStaticCodeCreateWithPath(app as CFURL, [], &code))
        var requirement: SecRequirement?
        try check(SecRequirementCreateWithString(text as CFString, [], &requirement))
        guard let code else { throw Failure.notSignedByUs("unreadable") }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        try check(SecStaticCodeCheckValidity(code, flags, requirement))
    }

    /// Read from the file rather than through `Bundle`, which caches by path.
    static func version(of app: URL) -> String? {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return plist["CFBundleShortVersionString"] as? String
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        // Streamed: a release is tens of megabytes and there is no reason to hold it twice.
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
