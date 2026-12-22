import Foundation

/// Identifies a provider. Any id is valid; the constants below are only the ones the code itself
/// has to name. A new cloud is a folder in `providers/` and needs nothing here.
public struct ProviderKind: RawRepresentable, Codable, Hashable, Sendable, CustomStringConvertible,
                            ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public var description: String { rawValue }

    public static let hetzner = ProviderKind("hetzner")
    public static let digitalOcean = ProviderKind("digitalocean")
    public static let aws = ProviderKind("aws")
    public static let linode = ProviderKind("linode")
    public static let vultr = ProviderKind("vultr")
    public static let scaleway = ProviderKind("scaleway")
    public static let boat = ProviderKind("boat")
    public static let existingHost = ProviderKind("existing-host")
    public static let mock = ProviderKind("mock")
}

/// One credential input a provider needs, described well enough that the settings
/// window can render the form without knowing anything about the provider.
public struct CredentialField: Codable, Hashable, Sendable, Identifiable {
    public enum Style: String, Codable, Sendable { case secret, plain }

    public var id: String { key }
    public let key: String
    public let label: String
    public let help: String
    public let style: Style
    public let environmentVariable: String?
    public let isOptional: Bool

    public init(key: String, label: String, help: String, style: Style = .secret,
                environmentVariable: String? = nil, isOptional: Bool = false) {
        self.key = key
        self.label = label
        self.help = help
        self.style = style
        self.environmentVariable = environmentVariable
        self.isOptional = isOptional
    }
}

/// Who the token belongs to, shown in the UI after a successful credential check.
public struct ProviderIdentity: Codable, Hashable, Sendable {
    public let accountLabel: String
    public let detail: String?

    public init(accountLabel: String, detail: String? = nil) {
        self.accountLabel = accountLabel
        self.detail = detail
    }
}

/// A saved provider login. Secret values are in the keychain under `\(id.uuidString).\(fieldKey)`;
/// only non-secret fields (a region, an account id) are stored inline.
public struct ProviderAccount: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var kind: ProviderKind
    public var label: String
    public var plainFields: [String: String]
    public var verifiedIdentity: ProviderIdentity?
    public var createdAt: Date

    public init(id: UUID = UUID(), kind: ProviderKind, label: String,
                plainFields: [String: String] = [:],
                verifiedIdentity: ProviderIdentity? = nil,
                createdAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.label = label
        self.plainFields = plainFields
        self.verifiedIdentity = verifiedIdentity
        self.createdAt = createdAt
    }

    /// Tolerant of fields added later — see `MachineSpec.init(from:)`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(ProviderKind.self, forKey: .kind)
        label = try container.decodeIfPresent(String.self, forKey: .label) ?? kind.rawValue
        plainFields = try container.decodeIfPresent([String: String].self, forKey: .plainFields) ?? [:]
        verifiedIdentity = try container.decodeIfPresent(ProviderIdentity.self, forKey: .verifiedIdentity)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    public func keychainAccount(for fieldKey: String) -> String {
        "\(id.uuidString).\(fieldKey)"
    }
}

public extension ProviderKind {
    /// True when the image catalogue differs from region to region.
    ///
    /// Only EC2: an AMI id is issued by one region and means nothing in another, so the
    /// "New machine" form has to re-read the catalogue when the region changes. Every other
    /// cloud here names an image the same everywhere — `ubuntu-24-04-x64` is that string in
    /// all of DigitalOcean's regions — and re-reading would cost a provider-plugin round
    /// trip for nothing. Paired with `ComputeProvider.scoped(toRegion:)`, which is the
    /// mechanism this flag decides when to use.
    var catalogueVariesByRegion: Bool { self == .aws }

    /// True when a machine that powers itself off is really off, and stops costing money.
    ///
    /// Idle shutdown runs `shutdown` on the machine. boat only documents stopping a sandbox
    /// through its API, where the stop also saves the disk, so a power-off from inside could
    /// lose work and keep billing.
    var supportsIdleShutdown: Bool { self != .boat }
}
