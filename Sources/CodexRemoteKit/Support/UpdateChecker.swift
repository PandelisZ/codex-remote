import Foundation

/// Checks whether a newer build exists.
///
/// The feed is a small JSON file published beside the site at
/// `https://codexremote.io/latest.json`, written by `Scripts/release.sh` at the same time
/// as the GitHub release. It is plain enough to check by hand:
///
/// ```bash
/// curl -s https://codexremote.io/latest.json
/// ```
///
/// Why not the GitHub API directly: it rate-limits unauthenticated callers to 60 requests
/// an hour per IP, which an app that checks on launch will hit on a shared network. The
/// feed is static, cached by the CDN, and carries the one thing the API does not — the
/// SHA-256 of the asset, so a damaged download is caught before it is unpacked.
public enum UpdateChecker {
    /// CODEX_REMOTE_UPDATE_FEED points a copy at another feed, to rehearse an update before a
    /// release. It cannot install anything a real feed could not: see `Updater.signingRequirement`.
    public static var feedURL: URL {
        ProcessInfo.processInfo.environment["CODEX_REMOTE_UPDATE_FEED"].flatMap(URL.init(string:))
            ?? URL(string: "https://codexremote.io/latest.json")!
    }

    public struct Release: Sendable, Equatable, Codable {
        public let version: String
        public let url: String
        public let sha256: String
        public let notes: String?
        public let publishedAt: String?
        public let minimumSystemVersion: String?

        public init(version: String, url: String, sha256: String, notes: String? = nil,
                    publishedAt: String? = nil, minimumSystemVersion: String? = nil) {
            self.version = version
            self.url = url
            self.sha256 = sha256
            self.notes = notes
            self.publishedAt = publishedAt
            self.minimumSystemVersion = minimumSystemVersion
        }
    }

    public enum Outcome: Sendable, Equatable {
        case upToDate
        case available(Release)
        /// Out, but not for this Mac's macOS.
        case needsNewerMacOS(Release)
    }

    public enum Failure: LocalizedError {
        case unreachable(String)
        case malformed(String)

        public var errorDescription: String? {
            switch self {
            case .unreachable(let detail): return "Could not reach the update feed: \(detail)"
            case .malformed(let detail): return "The update feed could not be read: \(detail)"
            }
        }
    }

    // MARK: - Checking

    public static func check(current: String = CodexRemoteVersion.current,
                             session: URLSession = .shared) async throws -> Outcome {
        var request = URLRequest(url: feedURL)
        request.timeoutInterval = 15
        // A cached feed would keep reporting the version that was current an hour ago.
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let data: Data
        do {
            let (body, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw Failure.unreachable("HTTP \(http.statusCode)")
            }
            data = body
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.unreachable(error.localizedDescription)
        }

        let release: Release
        do {
            release = try JSONDecoder().decode(Release.self, from: data)
        } catch {
            throw Failure.malformed(error.localizedDescription)
        }

        guard isNewer(release.version, than: current) else { return .upToDate }
        if let minimum = release.minimumSystemVersion {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            if isNewer(minimum, than: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)") {
                return .needsNewerMacOS(release)
            }
        }
        guard release.sha256.count == 64, release.sha256.allSatisfy(\.isHexDigit) else {
            throw Failure.malformed("release \(release.version) has no usable sha256")
        }
        return .available(release)
    }

    // MARK: - Versions

    /// Numeric component comparison. Deliberately not full semver: these are the project's
    /// own tags, and a pre-release suffix would need a release process that produces one.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ value: String) -> [Int] {
            value.split(whereSeparator: { $0 == "." || $0 == "v" })
                .compactMap { Int($0.prefix(while: \.isNumber)) }
        }
        let left = parts(candidate), right = parts(current)
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b }
        }
        return false
    }
}
