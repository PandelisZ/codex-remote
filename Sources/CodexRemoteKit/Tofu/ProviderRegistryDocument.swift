import Foundation

/// A provider registry: clouds expressed as data.
///
/// Every provider is one of these entries, including the ones the app ships with.
/// Each comes from a folder in `providers/` (see `ProviderFolder`), and the folders are compiled
/// into `site/registry.json`. That file is built into the app and also published, so a new cloud
/// reaches existing installs without a release, and anyone can host a registry of their own.
///
/// `docs/registry.md` describes the format.
///
/// An entry supplies HCL that OpenTofu runs with the credentials you gave it. `HCLRules` refuses
/// anything that would run commands or read files on this Mac, but what the HCL creates in the
/// cloud is up to its author, and OpenTofu downloads and runs the provider plugin it names. So
/// a registry is something you choose deliberately.
/// What does a provider's work.
public enum ProviderType: String, CaseIterable, Sendable {
    /// HCL in the entry, run by the bundled OpenTofu. Needs no Swift and no release.
    case openTofu = "opentofu"
    /// A client in the app, listed in `CustomProviders`. Needs a release.
    case custom
}

public struct ProviderRegistryDocument: Codable, Sendable, Equatable {
    /// Bumped only for breaking changes. A document from the future is refused rather than
    /// half-understood, because a partly-parsed cloud module is worse than no module.
    public static let supportedFormatVersion = 1

    public let formatVersion: Int
    public let name: String
    public let homepage: String?
    public let updated: String?
    public let providers: [Entry]

    public init(formatVersion: Int = supportedFormatVersion, name: String,
                homepage: String? = nil, updated: String? = nil, providers: [Entry]) {
        self.formatVersion = formatVersion
        self.name = name
        self.homepage = homepage
        self.updated = updated
        self.providers = providers
    }

    // MARK: - One cloud

    public struct Entry: Codable, Sendable, Equatable {
        /// Stable identifier, e.g. `hetzner`. Machines record this, so changing it orphans
        /// existing machines — pick one and keep it.
        public let id: String
        /// A `ProviderType`. Kept as text so a registry can list a type this build is too old
        /// to know: that one provider is skipped and the rest still work.
        public let type: String
        public let displayName: String
        public let blurb: String
        public let tokenHelpURL: String?
        /// Login user on this cloud's stock Ubuntu image.
        public let sshUser: String
        /// False when the cloud rejects duplicate public keys and the key has to be registered
        /// through its API first. That needs a native client, so it is only for built-in clouds.
        public let managesSSHKey: Bool
        public let logo: Logo?

        /// Which OpenTofu provider to use. Only for `opentofu`.
        public let provider: ProviderBlock?
        public let credentials: [Credential]
        /// Environment the OpenTofu provider reads, as templates. Left out, each credential
        /// goes to its own `environmentVariable`, which is what most providers want.
        /// Secrets travel here rather than in the HCL to keep them out of the state file.
        public let environment: [String: String]
        /// Values for `variable` blocks the HCL declares itself, as templates.
        public let variables: [String: String]

        /// HCL that creates exactly one machine, plus the outputs listed in `docs/registry.md`.
        /// Either inline text, or a URL with a SHA-256 to fetch it from.
        public let machineHCL: Source?
        /// Optional HCL of data sources and outputs only, used to fill the New machine form.
        public let catalogHCL: Source?
        /// Used when there is no catalog, or the catalog run fails.
        public let fallback: Capabilities?

        public init(id: String, type: String = ProviderType.openTofu.rawValue, displayName: String, blurb: String, tokenHelpURL: String? = nil,
                    sshUser: String = "root", managesSSHKey: Bool = true, logo: Logo? = nil,
                    provider: ProviderBlock? = nil, credentials: [Credential],
                    environment: [String: String]? = nil, variables: [String: String] = [:],
                    machineHCL: Source? = nil, catalogHCL: Source? = nil,
                    fallback: Capabilities? = nil) {
            self.id = id
            self.type = type
            self.displayName = displayName
            self.blurb = blurb
            self.tokenHelpURL = tokenHelpURL
            self.sshUser = sshUser
            self.managesSSHKey = managesSSHKey
            self.logo = logo
            self.provider = provider
            self.credentials = credentials
            self.environment = environment ?? Self.defaultEnvironment(credentials)
            self.variables = variables
            self.machineHCL = machineHCL
            self.catalogHCL = catalogHCL
            self.fallback = fallback
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            try self.init(
                id: c.decode(String.self, forKey: .id),
                type: c.decodeIfPresent(String.self, forKey: .type) ?? ProviderType.openTofu.rawValue,
                displayName: c.decode(String.self, forKey: .displayName),
                blurb: c.decodeIfPresent(String.self, forKey: .blurb) ?? "",
                tokenHelpURL: c.decodeIfPresent(String.self, forKey: .tokenHelpURL),
                sshUser: c.decodeIfPresent(String.self, forKey: .sshUser) ?? "root",
                managesSSHKey: c.decodeIfPresent(Bool.self, forKey: .managesSSHKey) ?? true,
                logo: c.decodeIfPresent(Logo.self, forKey: .logo),
                provider: c.decodeIfPresent(ProviderBlock.self, forKey: .provider),
                credentials: c.decodeIfPresent([Credential].self, forKey: .credentials) ?? [],
                environment: c.decodeIfPresent([String: String].self, forKey: .environment),
                variables: c.decodeIfPresent([String: String].self, forKey: .variables) ?? [:],
                machineHCL: c.decodeIfPresent(Source.self, forKey: .machineHCL),
                catalogHCL: c.decodeIfPresent(Source.self, forKey: .catalogHCL),
                fallback: c.decodeIfPresent(Capabilities.self, forKey: .fallback))
        }

        private static func defaultEnvironment(_ credentials: [Credential]) -> [String: String] {
            var result: [String: String] = [:]
            for credential in credentials {
                guard let name = credential.environmentVariable else { continue }
                result[name] = "{{\(credential.secret ? "secret" : "field").\(credential.key)}}"
            }
            return result
        }

        /// The same entry with its HCL fetched, which is what the app runs and caches.
        func with(machineHCL: String?, catalogHCL: String?) -> Entry {
            Entry(id: id, type: type, displayName: displayName, blurb: blurb, tokenHelpURL: tokenHelpURL,
                  sshUser: sshUser, managesSSHKey: managesSSHKey, logo: logo, provider: provider,
                  credentials: credentials, environment: environment, variables: variables,
                  machineHCL: machineHCL.map(Source.inline), catalogHCL: catalogHCL.map(Source.inline),
                  fallback: fallback)
        }
    }

    /// A single-colour mark: a white shape on a coloured tile. Kept as path data rather than an
    /// SVG document, so a registry cannot make the app render anything but a shape.
    public struct Logo: Codable, Sendable, Equatable {
        public let color: String
        public let viewBox: String
        public let path: String

        public init(color: String, viewBox: String, path: String) {
            self.color = color
            self.viewBox = viewBox
            self.path = path
        }
    }

    /// HCL, either written into the registry or fetched from a URL.
    ///
    /// Inline is fine for something small. Anything real is easier to read, diff and reuse
    /// as its own `.tf` file, and JSON is a poor host for a multi-line language.
    ///
    /// A remote source **must** carry a SHA-256. That is not bureaucracy: this HCL runs
    /// against the user's cloud credentials, and without a hash whoever serves that URL —
    /// or anyone who takes over the domain later — can change what gets applied, silently
    /// and after the registry was reviewed. The hash pins it to the bytes that were
    /// reviewed, so a registry can safely point at a file it does not host.
    public enum Source: Sendable, Equatable {
        case inline(String)
        case remote(url: String, sha256: String)

        public var inlineText: String? {
            if case .inline(let text) = self { return text }
            return nil
        }

        /// Text to validate against, for the checks that can run without fetching.
        var reviewableText: String {
            switch self {
            case .inline(let text): return text
            case .remote(let url, _): return url
            }
        }
    }


    public struct SourceCodingError: LocalizedError {
        public let detail: String
        public var errorDescription: String? { detail }
    }

    public struct ProviderBlock: Codable, Sendable, Equatable {
        /// Registry address, e.g. `hetznercloud/hcloud`.
        public let source: String
        /// Constraint, e.g. `~> 1.48`. Pinned on purpose: an unpinned provider means a
        /// machine built today and a machine built next month are not the same machine.
        public let version: String
        /// Body of the `provider "x" { … }` block. Usually empty.
        public let body: String

        public init(source: String, version: String, body: String = "") {
            self.source = source
            self.version = version
            self.body = body
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            source = try c.decode(String.self, forKey: .source)
            version = try c.decode(String.self, forKey: .version)
            body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        }
    }

    public struct Credential: Codable, Sendable, Equatable {
        public let key: String
        public let label: String
        /// Secret fields go to the keychain and are never written to disk or into state.
        public let secret: Bool
        public let help: String?
        /// Read from this environment variable when present, so a token already exported
        /// in your shell does not have to be typed again.
        public let environmentVariable: String?
        public let optional: Bool

        public init(key: String, label: String, secret: Bool = true, help: String? = nil,
                    environmentVariable: String? = nil, optional: Bool = false) {
            self.key = key
            self.label = label
            self.secret = secret
            self.help = help
            self.environmentVariable = environmentVariable
            self.optional = optional
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decode(String.self, forKey: .key)
            label = try c.decodeIfPresent(String.self, forKey: .label) ?? key
            secret = try c.decodeIfPresent(Bool.self, forKey: .secret) ?? true
            help = try c.decodeIfPresent(String.self, forKey: .help)
            environmentVariable = try c.decodeIfPresent(String.self, forKey: .environmentVariable)
            optional = try c.decodeIfPresent(Bool.self, forKey: .optional) ?? false
        }
    }

    /// A region, size or image in the New machine form. Only sizes use the numbers.
    public struct Option: Codable, Sendable, Equatable {
        public let id: String
        public let label: String
        public var country: String?
        public var vcpus: Int?
        public var memoryGB: Double?
        public var diskGB: Int?
        public var monthlyPrice: Double?
        public var currency: String?
        public var architecture: String?
        /// Regions that stock this size. Left out, every region does.
        public var regions: [String]?

        public init(id: String, label: String, vcpus: Int? = nil, memoryGB: Double? = nil) {
            self.id = id
            self.label = label
            self.vcpus = vcpus
            self.memoryGB = memoryGB
        }
    }

    public struct Capabilities: Codable, Sendable, Equatable {
        public let regions: [Option]
        public let sizes: [Option]
        public let images: [Option]
        public let defaultRegion: String?
        public let defaultSize: String?
        public let defaultImage: String?

        public init(regions: [Option], sizes: [Option], images: [Option],
                    defaultRegion: String? = nil, defaultSize: String? = nil,
                    defaultImage: String? = nil) {
            self.regions = regions
            self.sizes = sizes
            self.images = images
            self.defaultRegion = defaultRegion
            self.defaultSize = defaultSize
            self.defaultImage = defaultImage
        }
    }
}

extension ProviderRegistryDocument.Source: Codable {
    private enum Keys: String, CodingKey { case url, sha256 }

    public init(from decoder: Decoder) throws {
        // A bare string is inline HCL, which keeps small providers readable.
        if let single = try? decoder.singleValueContainer(), let text = try? single.decode(String.self) {
            self = .inline(text)
            return
        }
        let container = try decoder.container(keyedBy: Keys.self)
        let url = try container.decode(String.self, forKey: .url)
        guard let sha = try container.decodeIfPresent(String.self, forKey: .sha256),
              sha.count == 64, sha.allSatisfy(\.isHexDigit) else {
            throw ProviderRegistryDocument.SourceCodingError(
                detail: "`\(url)` has no valid sha256. Remote HCL runs against your cloud credentials, so it is pinned to the bytes that were reviewed — without a hash, whoever serves that URL can change what gets applied.")
        }
        self = .remote(url: url, sha256: sha.lowercased())
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .inline(let text):
            var container = encoder.singleValueContainer()
            try container.encode(text)
        case .remote(let url, let sha):
            var container = encoder.container(keyedBy: Keys.self)
            try container.encode(url, forKey: .url)
            try container.encode(sha, forKey: .sha256)
        }
    }
}

extension ProviderRegistryDocument {
    // MARK: - Validation

    public enum Invalid: LocalizedError, Equatable {
        case unsupportedVersion(found: Int)
        case noProviders
        case duplicateIDs([String])
        case entry(id: String, problem: String)

        public var errorDescription: String? {
            switch self {
            case .unsupportedVersion(let found):
                return "This registry is format version \(found); this build understands version \(supportedFormatVersion). Update Codex Remote, or point it at a registry it can read."
            case .noProviders:
                return "The registry parsed, but it lists no providers."
            case .duplicateIDs(let ids):
                return "Two providers share an id (\(ids.joined(separator: ", "))). Ids identify a machine's cloud, so they have to be unique."
            case .entry(let id, let problem):
                return "Provider `\(id)` is not usable: \(problem)"
            }
        }
    }

    /// Checked before anything is offered in the UI, so a malformed entry fails at the
    /// point it can be explained rather than halfway through creating a server.
    public func validated() throws -> ProviderRegistryDocument {
        guard formatVersion <= Self.supportedFormatVersion else {
            throw Invalid.unsupportedVersion(found: formatVersion)
        }
        guard !providers.isEmpty else { throw Invalid.noProviders }

        var seen = Set<String>()
        var duplicates: [String] = []
        for entry in providers where !seen.insert(entry.id).inserted { duplicates.append(entry.id) }
        guard duplicates.isEmpty else { throw Invalid.duplicateIDs(duplicates.sorted()) }

        for entry in providers {
            if let problem = entry.problem() { throw Invalid.entry(id: entry.id, problem: problem) }
        }
        return self
    }

    // MARK: - Templates

    /// Expands `{{secret.token}}`, `{{field.project}}` and `{{request.region}}`.
    ///
    /// Deliberately tiny: a registry should be readable by someone who has never seen this
    /// codebase, and an expression language would make a JSON file into a program.
    /// `{{random}}` is 48 random
    /// hex characters, for APIs that insist on a password nobody will use.
    /// An unknown placeholder expands to empty rather than throwing, because a provider
    /// that ignores a variable it does not need is normal.
    public static func expand(_ template: String,
                              fields: [String: String],
                              secrets: [String: String],
                              request: [String: String] = [:]) -> String {
        var result = ""
        var rest = Substring(template)
        while let open = rest.range(of: "{{") {
            result += rest[rest.startIndex..<open.lowerBound]
            guard let close = rest.range(of: "}}", range: open.upperBound..<rest.endIndex) else {
                // An unclosed placeholder is literal text, not a parse error.
                result += rest[open.lowerBound...]
                return result
            }
            let token = rest[open.upperBound..<close.lowerBound]
                .trimmingCharacters(in: .whitespaces)
            let parts = token.split(separator: ".", maxSplits: 1).map(String.init)
            if token == "random" {
                result += (0..<24).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
            } else if parts.count == 2 {
                switch parts[0] {
                case "secret": result += secrets[parts[1]] ?? ""
                case "field": result += fields[parts[1]] ?? ""
                case "request": result += request[parts[1]] ?? ""
                default: break
                }
            }
            rest = rest[close.upperBound...]
        }
        result += rest
        return result
    }
}
