import Foundation

/// The clouds Codex Remote knows how to drive.
///
/// Every one is a folder in `providers/`, and its `type` says what runs it: OpenTofu, or a
/// Swift client listed in `CustomProviders`. More can arrive at run time from a registry.
public final class ProviderRegistry: @unchecked Sendable {
    public static let shared = ProviderRegistry()

    typealias NativeClient = @Sendable (ProviderAccount, [String: Secret]) throws -> ComputeProvider

    /// Codex Remote's own API clients. OpenTofu models no power state and needs a plugin
    /// downloaded before it can answer anything, so where one of these exists, pausing, status
    /// polling and the New machine form go through it. OpenTofu still owns creating and deleting.
    private static let nativeClients: [ProviderKind: NativeClient] = [
        .hetzner: { _, secrets in
            HetznerProvider(token: try required("token", "API token", secrets, "Hetzner Cloud"))
        },
        .digitalOcean: { _, secrets in
            DigitalOceanProvider(token: try required("token", "Personal access token", secrets, "DigitalOcean"))
        },
        .aws: { account, secrets in
            let key = try required("accessKeyID", "Access key", secrets, "Amazon EC2")
            let secret = try required("secretAccessKey", "Access key", secrets, "Amazon EC2")
            let region = account.plainFields["region"]
                ?? ProcessInfo.processInfo.environment["AWS_REGION"] ?? "us-east-1"
            return AWSProvider(accessKeyID: key.raw, secretAccessKey: secret,
                               sessionToken: secrets["sessionToken"]?.raw, region: region)
        },
    ]

    static var nativeClouds: Set<ProviderKind> { Set(nativeClients.keys) }

    private static func required(_ key: String, _ label: String, _ secrets: [String: Secret],
                                 _ provider: String) throws -> Secret {
        guard let value = secrets[key] else {
            throw ProviderError.missingCredential(field: label, provider: provider)
        }
        return value
    }

    private let lock = Lock()
    private var descriptors: [ProviderKind: ProviderDescriptor] = [:]
    private var order: [ProviderKind] = []
    private let builtIn: Set<ProviderKind>

    init() {
        builtIn = Set(Self.bundled.providers.map { ProviderKind($0.id) })
        for entry in Self.bundled.providers {
            if let descriptor = Self.descriptor(for: entry) { register(descriptor) }
        }
    }

    /// The clouds built into the app, compiled from `providers/`.
    static let bundled: ProviderRegistryDocument = {
        do {
            return try JSONDecoder().decode(ProviderRegistryDocument.self,
                                            from: Data(PackageResources.registry_json)).validated()
        } catch {
            // Only possible in a checkout, such as after a merge conflict: a test holds releases
            // to the folders. Carrying on is what lets `provider build` write a good file again.
            Log.shared.warn("registry", "The built-in clouds could not be read: \(error.localizedDescription)")
            return ProviderRegistryDocument(name: "", providers: [])
        }
    }()

    /// Turns an entry into something usable, or nil when this build has nothing that can run it.
    /// To support another type, add it to `ProviderType` and answer it here.
    static func descriptor(for entry: ProviderRegistryDocument.Entry) -> ProviderDescriptor? {
        let kind = ProviderKind(entry.id)
        let signIn: ProviderSignIn?
        let make: @Sendable (ProviderAccount, [String: Secret]) throws -> ComputeProvider
        switch ProviderType(rawValue: entry.type) {
        case .openTofu:
            guard let module = TofuModule(entry: entry) else { return nil }
            let native = nativeClients[kind]
            signIn = nil
            make = { account, secrets in
                TofuProvider(module: module, account: account, secrets: secrets,
                             runtime: try native?(account, secrets))
            }
        case .custom:
            guard let custom = CustomProviders.all[kind] else { return nil }
            signIn = custom.signIn
            make = custom.make
        case nil:
            return nil
        }
        return ProviderDescriptor(kind: kind, displayName: entry.displayName, blurb: entry.blurb,
                                  credentialFields: entry.credentialFields,
                                  tokenHelpURL: entry.tokenHelpURL, logo: entry.logo,
                                  signIn: signIn, make: make)
    }

    /// Adds the clouds in a fetched registry.
    ///
    /// One that shares an id with a built-in cloud is skipped. Its HCL would otherwise start
    /// receiving credentials the user saved for the reviewed version. So is one this build
    /// cannot run, such as a custom provider that ships in the next release.
    public func add(_ document: ProviderRegistryDocument) {
        for entry in document.providers where !builtIn.contains(ProviderKind(entry.id)) {
            guard let descriptor = Self.descriptor(for: entry) else {
                Log.shared.info("registry", "\(entry.displayName) needs a newer version of Codex Remote.")
                continue
            }
            register(descriptor)
        }
    }

    public func isBuiltIn(_ kind: ProviderKind) -> Bool { builtIn.contains(kind) }

    func register(_ descriptor: ProviderDescriptor) {
        lock.lock(); defer { lock.unlock() }
        if descriptors[descriptor.kind] == nil { order.append(descriptor.kind) }
        descriptors[descriptor.kind] = descriptor
    }

    public var all: [ProviderDescriptor] {
        lock.lock(); defer { lock.unlock() }
        // A machine the user already owns is not a cloud, so it goes last whatever was added.
        return (order.filter { $0 != .existingHost } + order.filter { $0 == .existingHost })
            .compactMap { descriptors[$0] }
    }

    public func descriptor(for kind: ProviderKind) -> ProviderDescriptor? {
        lock.lock(); defer { lock.unlock() }
        return descriptors[kind]
    }

    /// Resolves an account's secrets out of the credential store and builds the provider.
    public func provider(for account: ProviderAccount, credentials: CredentialStore) throws -> ComputeProvider {
        guard let descriptor = descriptor(for: account.kind) else {
            throw ProviderError.unsupported("this provider", provider: account.kind.rawValue)
        }
        if let signIn = descriptor.signIn { return try signIn.make(account, credentials) }
        var secrets: [String: Secret] = [:]
        for field in descriptor.credentialFields where field.style == .secret {
            // The environment comes first on purpose. It is what CI and a shell that
            // already exports HCLOUD_TOKEN use, it needs no unlock, and it avoids the
            // macOS keychain prompt that otherwise blocks a headless run indefinitely
            // whenever the reading binary's signature has changed.
            if let envName = field.environmentVariable,
               let value = LoginShellEnvironment.shared.value(
                   for: envName, allowed: LoginShellEnvironment.declaredVariables(self)),
               !value.isEmpty {
                secrets[field.key] = Secret(value)
                continue
            }
            if let value = try credentials.read(account.keychainAccount(for: field.key)), !value.isEmpty {
                secrets[field.key] = value
            } else if !field.isOptional {
                throw ProviderError.missingCredential(field: field.label, provider: descriptor.displayName)
            }
        }
        return try descriptor.make(account, secrets)
    }
}
