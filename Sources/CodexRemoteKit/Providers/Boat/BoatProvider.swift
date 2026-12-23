import Foundation

/// boat (https://docs.boat.dev/api/v1): full Ubuntu VMs billed per second.
///
/// A custom provider, because boat has no OpenTofu provider. Three things
/// differ from the clouds next to it. The account is a browser sign-in, not a pasted token.
/// A sandbox stops itself after an hour unless told otherwise. And every resume can land on
/// a different host, so the address, the SSH port and the host key are all re-read each time.
public struct BoatProvider: ComputeProvider {
    public let kind = ProviderKind.boat
    public let displayName = "boat"
    private let http: HTTPClient
    private let auth: BoatSession
    private let retryDelay: UInt64

    static let credentialKey = "oauth"
    private static let machineLabel = "codex-remote-machine"
    private static let dashboard = "https://boat.dev/dashboard"

    init(auth: BoatSession, session: URLSession = .shared, retryDelay: UInt64 = 3_000_000_000) {
        self.auth = auth
        self.retryDelay = retryDelay
        http = HTTPClient(providerName: "boat", baseURL: URL(string: "https://boat.dev/api/v1")!,
                          session: session)
    }

    static let custom = CustomProvider(signIn: ProviderSignIn(
        credentialKey: credentialKey,
        buttonTitle: "Sign in with boat",
        authorize: { open in try await BoatOAuth().signIn(open: open).secret() },
        revoke: { secret in
            if let tokens = try? BoatTokens(secret: secret) { await BoatOAuth().revoke(tokens) }
        },
        make: { account, credentials in
            BoatProvider(auth: BoatSession(credentials: credentials,
                                           keychainAccount: account.keychainAccount(for: credentialKey)))
        }))

    // MARK: - Protocol

    public func verify() async throws -> ProviderIdentity {
        let user = try await json(MeEnvelope.self, "GET", "me").user
        let limits = try await json(Limits.self, "GET", "limits")
        guard let label = user.login ?? user.email ?? user.id else {
            throw HTTPError.decoding("the account has no name", provider: displayName)
        }
        let detail = limits.canStart == false
            ? "cannot start sandboxes yet; check the plan at \(Self.dashboard)"
            : nil
        return ProviderIdentity(accountLabel: label, detail: detail)
    }

    public func capabilities() async throws -> ProviderCapabilities {
        let limits = try await json(Limits.self, "GET", "limits")
        // xlarge and large need a bigger plan; offering them would only fail at create time.
        let unavailable = Set((limits.machineTypes ?? []).filter { !$0.available }.map(\.type))
        let hourly = limits.overagePrices?.vmHourDollars
        let sizes = Self.sizes.filter { !unavailable.contains($0.slug) }.map { size in
            InstanceSize(slug: size.slug, name: size.slug, vcpus: size.vcpus, memoryGB: size.memoryGB,
                         diskGB: size.diskGB, monthlyPrice: hourly.map { $0 * size.rate * 730 })
        }
        return ProviderCapabilities(
            // boat picks the location itself and takes no preference.
            regions: [Region(slug: Self.region, name: "Europe, chosen by boat")],
            sizes: sizes,
            images: [OSImage(slug: Self.image, name: "Ubuntu 24.04 LTS", family: "ubuntu")],
            recommendedImage: Self.image,
            recommendedSize: sizes.first { $0.slug == "default" }?.slug ?? sizes.first?.slug ?? "default",
            recommendedRegion: Self.region)
    }

    /// boat has no account-wide key list. Keys go on a running sandbox, in `authorizeSSHKey`.
    public func ensureSSHKey(name: String, publicKey: String) async throws -> String { "" }

    public func createInstance(_ request: InstanceRequest) async throws -> Instance {
        if let snapshot = request.snapshot {
            do {
                return try await create(request, from: snapshot)
            } catch HTTPError.status(let status, _, let detail) where (400..<500).contains(status) {
                // Deleted since we looked, or too big for this size. The stock image still works.
                Log.shared.warn("boat", "Could not start from snapshot \(snapshot) (\(detail)); using the stock image.")
            }
        }
        return try await create(request, from: nil)
    }

    private func create(_ request: InstanceRequest, from snapshot: String?) async throws -> Instance {
        let body = CreateBody(name: String(request.name.prefix(120)), type: request.size,
                              labels: request.labels.merging([Self.machineLabel: request.workspaceKey]) { $1 },
                              from: snapshot)
        // Distinct per body: boat refuses a key it has already seen with a different request.
        let key = snapshot == nil ? request.workspaceKey : "\(request.workspaceKey)-snapshot"
        do {
            // The key makes a lost response safe to retry without paying for a second sandbox.
            let created = try await retrying("idempotency_in_progress") {
                try await json(SandboxEnvelope.self, "POST", "sandboxes", body: body,
                               headers: ["Idempotency-Key": key])
            }
            return normalize(created.sandbox)
        } catch HTTPError.status(_, _, let detail) where detail.contains("trial_auto_stop_required") {
            throw ProviderError.creationFailed("""
            boat's free trial stops every sandbox after two hours, so it cannot hold a machine \
            that stays up. Start a paid plan at \(Self.dashboard) and try again.
            """)
        }
    }

    public func instance(id: String) async throws -> Instance? {
        do {
            let sandbox = try await json(SandboxEnvelope.self, "GET", "sandboxes/\(id)").sandbox
            if sandbox.state == "error" {
                // Nothing here recovers by waiting, so do not let the caller poll until it times out.
                throw ProviderError.creationFailed("boat reports sandbox \(id) as failed: "
                                                   + (sandbox.error ?? "no reason given"))
            }
            return normalize(sandbox)
        } catch HTTPError.status(404, _, _) {
            return nil
        }
    }

    public func listInstances() async throws -> [Instance] {
        try await list(label: "managed-by=codex-remote")
    }

    public func power(_ action: PowerAction, instanceID: String) async throws {
        switch action {
        case .start:
            // The stored "never auto-stop" setting survives a resume.
            _ = try await retrying("sandbox_stopping") {
                try await json(EmptyResponse.self, "POST", "sandboxes/\(instanceID)/resume", body: EmptyBody())
            }
        case .stop:
            _ = try await json(EmptyResponse.self, "POST", "sandboxes/\(instanceID)/stop", body: EmptyBody())
        case .reboot:
            throw ProviderError.unsupported("rebooting. Pause the machine and resume it instead",
                                            provider: displayName)
        }
    }

    public func destroyInstance(id: String) async throws {
        guard id.hasPrefix("bx_") else {
            // A create whose answer never arrived leaves only our own key to find it by.
            for orphan in try await list(label: "\(Self.machineLabel)=\(id)") {
                try await destroyInstance(id: orphan.id)
            }
            return
        }
        do {
            _ = try await json(EmptyResponse.self, "DELETE", "sandboxes/\(id)",
                               headers: ["X-Ascii-Confirm-Delete": id])
        } catch HTTPError.status(404, _, _) {
            // Already gone; deleting is meant to be idempotent.
        }
    }

    public func defaultSSHUser(forImage image: String) -> String { "user" }

    public func authorizeSSHKey(_ publicKey: String, instanceID: String) async throws -> String? {
        let key = publicKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await retrying("sandbox_restoring", "sandbox_securing", "sandbox_starting") {
            try await json(SSHKeyEnvelope.self, "POST", "sandboxes/\(instanceID)/sshkey",
                           body: ["key": key]).hostKey
        }
    }

    // MARK: - Snapshots

    public var imageIncludesAgents: Bool { true }

    /// Old enough that the next machine is better set up afresh and saved again.
    private static let snapshotLifetime: TimeInterval = 30 * 24 * 3600

    public func setupSnapshot(named name: String) async -> SetupSnapshotState {
        do {
            let saved = try await json(SnapshotEnvelope.self, "GET", "saved-snapshots/\(name)").snapshot
            let age = saved.createdAt.flatMap(Self.parseDate).map { Date().timeIntervalSince($0) } ?? 0
            switch saved.status {
            case "ready": return age < Self.snapshotLifetime ? .ready : .missing
            // Another machine is being saved under this name right now.
            case "saving": return .unavailable
            default: return .missing
            }
        } catch HTTPError.status(404, _, _) {
            return .missing
        } catch {
            Log.shared.info("boat", "Snapshots are not available: \(error.localizedDescription) "
                            + "If this login is older than snapshots, sign in to boat again to allow them.")
            return .unavailable
        }
    }

    public func saveSetupSnapshot(named name: String, instanceID: String) async throws {
        var saved = try await json(SnapshotEnvelope.self, "POST", "saved-snapshots",
                                   body: ["sandboxId": instanceID, "name": name]).snapshot
        for _ in 0..<60 where saved.status == "saving" {
            try await Task.sleep(nanoseconds: retryDelay)
            saved = try await json(SnapshotEnvelope.self, "GET", "saved-snapshots/\(name)").snapshot
        }
        guard saved.status == "ready" else {
            throw ProviderError.creationFailed("the snapshot is \(saved.status)"
                                               + (saved.error.map { ": \($0)" } ?? ""))
        }
    }

    // MARK: - Plumbing

    private func json<T: Decodable>(_ type: T.Type, _ method: String, _ path: String,
                                    query: [String: String] = [:], body: Encodable? = nil,
                                    headers: [String: String] = [:]) async throws -> T {
        func send(_ token: String) async throws -> T {
            try await http.json(type, method, path, query: query, body: body,
                                headers: headers.merging(["Authorization": "Bearer \(token)"]) { $1 })
        }
        let token = try await auth.accessToken()
        do {
            return try await send(token)
        } catch HTTPError.status(401, _, _) {
            // A refresh in another process ends the old token at once, mid-request or not.
            return try await send(try await auth.accessToken(rejected: token))
        }
    }

    /// Waits out the short-lived states boat names in its error codes.
    private func retrying<T>(_ codes: String..., operation: () async throws -> T) async throws -> T {
        for _ in 0..<40 {
            do { return try await operation() }
            catch HTTPError.status(_, _, let detail) where codes.contains(where: detail.hasPrefix) {
                try await Task.sleep(nanoseconds: retryDelay)
            }
        }
        return try await operation()
    }

    private func list(label: String) async throws -> [Instance] {
        var found: [Instance] = []
        var cursor: String?
        repeat {
            var query = ["limit": "200", "label": label]
            query["cursor"] = cursor
            let page = try await json(SandboxList.self, "GET", "sandboxes", query: query)
            found += page.sandboxes.map(normalize)
            cursor = page.pageInfo?.hasMore == true ? page.pageInfo?.nextCursor : nil
        } while cursor != nil
        return found
    }

    // MARK: - Mapping

    private static let region = "europe"
    private static let image = "ubuntu-24.04"
    /// https://docs.boat.dev/pricing. `rate` is the multiple of the `default` hourly price;
    /// the price itself comes from the account's own limits.
    private static let sizes: [(slug: String, vcpus: Int, memoryGB: Double, diskGB: Int, rate: Double)] = [
        ("small", 2, 4, 51, 0.5), ("default", 4, 8, 51, 1),
        ("large", 8, 16, 111, 2), ("xlarge", 16, 32, 251, 50.0 / 9),
    ]

    private func normalize(_ sandbox: Sandbox) -> Instance {
        let endpoint = sandbox.sshEndpoint.flatMap(Self.parseEndpoint)
        let address = endpoint?.host ?? sandbox.ip
        let isIPv6 = address?.contains(":") == true
        return Instance(
            id: sandbox.id, name: sandbox.name ?? sandbox.id, state: Self.mapState(sandbox.state),
            publicIPv4: isIPv6 ? nil : address, publicIPv6: isIPv6 ? address : nil,
            region: Self.region, size: sandbox.type ?? "default", image: Self.image,
            createdAt: sandbox.createdAt.flatMap(Self.parseDate),
            providerKind: .boat, sshPort: endpoint?.port ?? 22)
    }

    /// `203.0.113.10:22001`, given when a sandbox has no public IPv4 of its own.
    static func parseEndpoint(_ endpoint: String) -> (host: String, port: Int)? {
        guard let colon = endpoint.lastIndex(of: ":"),
              let port = Int(endpoint[endpoint.index(after: colon)...]), (1...65535).contains(port),
              colon != endpoint.startIndex else { return nil }
        return (String(endpoint[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]")), port)
    }

    /// boat sends some timestamps with fractional seconds and some without.
    static func parseDate(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }

    static func mapState(_ state: String) -> InstanceState {
        switch state {
        case "init", "provisioning", "provisioned", "cloning": return .provisioning
        // All three are up. `running` means boat's own agent is busy, `idle` that it is not.
        case "ready", "idle", "running": return .running
        case "archiving": return .stopping
        case "archived": return .stopped
        case "cancelled": return .deleted
        default: return .unknown
        }
    }
}

// MARK: - Wire types

private struct EmptyBody: Encodable {}

private struct Sandbox: Decodable {
    let id: String
    let name: String?
    let state: String
    let type: String?
    let ip: String?
    let sshEndpoint: String?
    let error: String?
    let createdAt: String?
}
private struct SandboxEnvelope: Decodable { let sandbox: Sandbox }
private struct SandboxList: Decodable {
    let sandboxes: [Sandbox]
    let pageInfo: PageInfo?
    struct PageInfo: Decodable { let nextCursor: String?; let hasMore: Bool? }
}
private struct SnapshotEnvelope: Decodable {
    let snapshot: Snapshot
    struct Snapshot: Decodable {
        let status: String
        let createdAt: String?
        let error: String?
    }
}
private struct SSHKeyEnvelope: Decodable { let hostKey: String? }

private struct MeEnvelope: Decodable {
    let user: User
    struct User: Decodable { let id: String?; let login: String?; let email: String? }
}

private struct Limits: Decodable {
    let canStart: Bool?
    let machineTypes: [MachineType]?
    let overagePrices: Prices?
    struct MachineType: Decodable { let type: String; let available: Bool }
    struct Prices: Decodable { let vmHourDollars: Double? }
}

private struct CreateBody: Encodable {
    let name: String
    let type: String
    let labels: [String: String]
    let from: String?

    enum CodingKeys: String, CodingKey { case name, type, labels, from, ttlSeconds, noEnv, requireDiskRetention }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(type, forKey: .type)
        try container.encode(labels, forKey: .labels)
        try container.encodeIfPresent(from, forKey: .from)
        // An explicit null: leaving it out means "stop after an hour", mid-task or not.
        try container.encodeNil(forKey: .ttlSeconds)
        // The agents here run unattended, so keep the account's own secrets off the machine.
        try container.encode(true, forKey: .noEnv)
        // Refuse up front if a stop would erase the disk, because Pause is a stop.
        try container.encode(true, forKey: .requireDiskRetention)
    }
}
