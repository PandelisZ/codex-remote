import Foundation

public enum ProviderError: LocalizedError {
    case missingCredential(field: String, provider: String)
    case unsupported(String, provider: String)
    case unknownAccount
    case instanceNotFound(String)
    case creationFailed(String)
    case timeout(String)

    public var errorDescription: String? {
        switch self {
        case .missingCredential(let field, let provider):
            return "\(provider) needs a value for \(field). Add it in Codex Remote → Settings → Providers."
        case .unsupported(let what, let provider):
            return "\(provider) does not support \(what)."
        case .unknownAccount:
            return "That provider account is no longer connected. Add it again in Codex Remote → Settings → Providers."
        case .instanceNotFound(let id):
            return "The provider no longer knows about instance \(id). It may have been deleted outside Codex Remote."
        case .creationFailed(let detail):
            return "Could not create the server: \(detail)"
        case .timeout(let detail):
            return "Timed out: \(detail)"
        }
    }
}

/// The whole provider surface Codex Remote needs. Everything above this protocol — the
/// provisioning pipeline, the SSH bootstrap, the Codex registration, the menu bar —
/// is provider-agnostic, so a new cloud is this protocol plus a registry entry.
public protocol ComputeProvider: Sendable {
    var kind: ProviderKind { get }
    var displayName: String { get }

    /// Confirms the credentials work and says whose account they are.
    func verify() async throws -> ProviderIdentity

    /// Regions, machine sizes and images, for the "New machine" form.
    func capabilities() async throws -> ProviderCapabilities

    /// Registers `publicKey` with the provider (idempotent) and returns the provider-side id
    /// to pass in `InstanceRequest.sshKeyIdentifiers`.
    func ensureSSHKey(name: String, publicKey: String) async throws -> String

    func createInstance(_ request: InstanceRequest) async throws -> Instance
    func instance(id: String) async throws -> Instance?
    func listInstances() async throws -> [Instance]
    func power(_ action: PowerAction, instanceID: String) async throws
    func destroyInstance(id: String) async throws

    /// Puts `publicKey` on a machine that is already running, for a provider that cannot do
    /// it at create time, and returns the machine's SSH host key if the provider vouches for it.
    ///
    /// Called every time a machine comes up, so it has to be idempotent. The default does
    /// nothing, which is right wherever `ensureSSHKey` already covered it.
    func authorizeSSHKey(_ publicKey: String, instanceID: String) async throws -> String?

    /// True when the stock image ships up-to-date copies of Codex and Claude Code.
    var imageIncludesAgents: Bool { get }

    /// Whether a snapshot of an already set-up machine exists under this name. The default
    /// is `.unavailable`, for a provider that has no snapshots or cannot use them.
    func setupSnapshot(named name: String) async -> SetupSnapshotState

    /// Saves the machine's disk under `name`, replacing any older one, and returns once the
    /// copy is complete: anything written to the machine before then could end up in it.
    func saveSetupSnapshot(named name: String, instanceID: String) async throws

    /// Login name on the provider's stock image for this OS family.
    func defaultSSHUser(forImage image: String) -> String

    /// The same provider aimed at a different region.
    ///
    /// Most clouds name an image the same everywhere — `ubuntu-24-04-x64` is that string in
    /// every DigitalOcean region — so the catalogue does not depend on where you ask from,
    /// and the default returns `self`. EC2 is the exception: an AMI id is only valid in the
    /// region that issued it, so asking the account's home region which image to use and
    /// then launching somewhere else produces an instance pointing at an AMI that does not
    /// exist there. `ProviderKind.catalogueVariesByRegion` says when this matters.
    func scoped(toRegion region: String) -> ComputeProvider
}

public enum SetupSnapshotState: Sendable, Equatable {
    case ready
    /// None yet, or one too old to use. Worth saving.
    case missing
    case unavailable
}

public extension ComputeProvider {
    var imageIncludesAgents: Bool { false }

    func setupSnapshot(named name: String) async -> SetupSnapshotState { .unavailable }

    func saveSetupSnapshot(named name: String, instanceID: String) async throws {
        throw ProviderError.unsupported("snapshots", provider: displayName)
    }

    func defaultSSHUser(forImage image: String) -> String { "root" }

    func scoped(toRegion region: String) -> ComputeProvider { self }

    func authorizeSSHKey(_ publicKey: String, instanceID: String) async throws -> String? { nil }

    /// Gets a running instance ready to accept Codex Remote's SSH connection.
    func prepareSSH(_ instance: Instance) async throws {
        let publicKey = try await SSHKeyManager.ensureKeyPair().publicKey
        guard let hostKey = try await authorizeSSHKey(publicKey, instanceID: instance.id),
              let address = instance.sshAddress else { return }
        try await SSHConfigManager.pinHostKey(hostKey, address: address, port: instance.sshPort ?? 22)
    }

    /// Generic create-then-poll. Providers rarely need to override this.
    func waitForRunningInstance(
        id: String,
        timeout: TimeInterval = 300,
        onPoll: ((Instance) -> Void)? = nil
    ) async throws -> Instance {
        let deadline = Date().addingTimeInterval(timeout)
        var delay: UInt64 = 2_000_000_000
        while Date() < deadline {
            guard let current = try await instance(id: id) else {
                throw ProviderError.instanceNotFound(id)
            }
            onPoll?(current)
            if current.state == .running, current.sshAddress != nil { return current }
            if current.state == .deleted {
                throw ProviderError.creationFailed("The provider deleted instance \(id) while it was booting.")
            }
            try await Task.sleep(nanoseconds: delay)
            delay = min(delay + 1_000_000_000, 6_000_000_000)
        }
        throw ProviderError.timeout("instance \(id) did not reach a running state with an IP within \(Int(timeout))s")
    }
}

/// For a provider whose account is a browser sign-in rather than fields to fill in.
///
/// Such a credential changes over its life, so the provider is built with the store it lives
/// in instead of a value read once.
public struct ProviderSignIn: Sendable {
    /// Where the credential is kept, as `ProviderAccount.keychainAccount(for:)` takes it.
    public let credentialKey: String
    public let buttonTitle: String
    /// Runs the sign-in. `open` shows a URL to the user; the result is what to store.
    public let authorize: @Sendable (_ open: @Sendable (URL) -> Void) async throws -> Secret
    public let revoke: @Sendable (Secret) async -> Void
    public let make: @Sendable (ProviderAccount, CredentialStore) throws -> ComputeProvider

    public init(credentialKey: String, buttonTitle: String,
                authorize: @escaping @Sendable (_ open: @Sendable (URL) -> Void) async throws -> Secret,
                revoke: @escaping @Sendable (Secret) async -> Void,
                make: @escaping @Sendable (ProviderAccount, CredentialStore) throws -> ComputeProvider) {
        self.credentialKey = credentialKey
        self.buttonTitle = buttonTitle
        self.authorize = authorize
        self.revoke = revoke
        self.make = make
    }
}

/// Static description of a provider, available before any credentials exist — this is what
/// the settings UI enumerates when the user goes to add an account.
public struct ProviderDescriptor: Sendable, Identifiable {
    public var id: String { kind.rawValue }
    public let kind: ProviderKind
    public let displayName: String
    public let blurb: String
    public let credentialFields: [CredentialField]
    public let tokenHelpURL: String?
    public let logo: ProviderRegistryDocument.Logo?
    /// Set when the account is a browser sign-in. `make` is not used then.
    public let signIn: ProviderSignIn?
    /// Builds a live provider from an account plus its resolved secrets.
    public let make: @Sendable (ProviderAccount, [String: Secret]) throws -> ComputeProvider

    public init(kind: ProviderKind, displayName: String, blurb: String,
                credentialFields: [CredentialField], tokenHelpURL: String? = nil,
                logo: ProviderRegistryDocument.Logo? = nil,
                signIn: ProviderSignIn? = nil,
                make: @escaping @Sendable (ProviderAccount, [String: Secret]) throws -> ComputeProvider) {
        self.kind = kind
        self.displayName = displayName
        self.blurb = blurb
        self.credentialFields = credentialFields
        self.tokenHelpURL = tokenHelpURL
        self.logo = logo
        self.signIn = signIn
        self.make = make
    }
}
