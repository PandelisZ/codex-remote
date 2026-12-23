import XCTest
@testable import CodexRemoteKit

/// Answers requests from a closure, so the boat client can be run without boat.
private final class StubProtocol: URLProtocol, @unchecked Sendable {
    struct Call: Sendable { let method: String; let url: URL; let headers: [String: String]; let body: String }
    typealias Handler = @Sendable (Call) -> (Int, String)

    private static let lock = Lock()
    nonisolated(unsafe) private static var handler: Handler?
    nonisolated(unsafe) private static var recorded: [Call] = []

    static func session(_ handler: @escaping Handler) -> URLSession {
        lock.withLock { self.handler = handler; recorded = [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: configuration)
    }
    static var calls: [Call] { lock.withLock { recorded } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
                body.append(contentsOf: buffer[..<count])
            }
            stream.close()
        }
        let call = Call(method: request.httpMethod ?? "", url: request.url!,
                        headers: request.allHTTPHeaderFields ?? [:], body: String(decoding: body, as: UTF8.self))
        let handler = Self.lock.withLock { Self.recorded.append(call); return Self.handler! }
        let (status, text) = handler(call)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: call.url, statusCode: status,
                                                              httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class BoatTests: XCTestCase {
    private let key = "account.oauth"
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("boat-\(UUID().uuidString)")
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: directory) }

    private func store(access: String = "old", expiresIn: TimeInterval = 3600) throws -> InMemoryCredentialStore {
        let tokens = BoatTokens(accessToken: access, refreshToken: "refresh-1",
                                expiresAt: Date().addingTimeInterval(expiresIn))
        return InMemoryCredentialStore([key: try tokens.secret()])
    }

    private func auth(_ store: CredentialStore, _ session: URLSession) -> BoatSession {
        BoatSession(credentials: store, keychainAccount: key, oauth: BoatOAuth(session: session),
                    lockDirectory: directory)
    }

    private func provider(_ store: CredentialStore, _ session: URLSession) -> BoatProvider {
        BoatProvider(auth: auth(store, session), session: session, retryDelay: 1_000_000)
    }

    private static let freshTokens = """
    {"access_token":"new","refresh_token":"refresh-2","expires_in":3600,"token_type":"Bearer",
     "scope":"\(BoatOAuth.scopes.joined(separator: " "))"}
    """

    private static func sandbox(_ state: String, extra: String = "") -> String {
        """
        {"ok":true,"type":"sandbox.info","sandbox":{"id":"bx_23456789","name":"dev","state":"\(state)",
         "type":"default","ip":"203.0.113.10","createdAt":"2026-05-31T12:00:00.123Z"\(extra)}}
        """
    }

    private static func failure(_ code: String) -> String {
        #"{"ok":false,"type":"sandbox.error","code":"\#(code)","message":"m","error":{"code":"\#(code)","message":"m"}}"#
    }

    private let request = InstanceRequest(name: "dev", region: "europe", size: "default", image: "ubuntu-24.04",
                                          sshKeyIdentifiers: [], labels: ["managed-by": "codex-remote"],
                                          workspaceKey: "machine-uuid")

    // MARK: - Tokens

    /// RFC 7636, appendix B.
    func testPKCEChallengeMatchesTheRFC() {
        XCTAssertEqual(PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk", state: "s").challenge,
                       "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    /// A refresh token works once, and using it twice ends the connection.
    func testConcurrentCallersSpendTheRefreshTokenOnce() async throws {
        let session = StubProtocol.session { _ in Thread.sleep(forTimeInterval: 0.2); return (200, Self.freshTokens) }
        let store = try store(expiresIn: -1)
        let tokens = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<8 { group.addTask { try await self.auth(store, session).accessToken() } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        XCTAssertEqual(tokens, Array(repeating: "new", count: 8))
        XCTAssertEqual(StubProtocol.calls.count, 1)
        XCTAssertTrue(StubProtocol.calls[0].body.contains("refresh_token=refresh-1"))
        XCTAssertEqual(try BoatTokens(secret: XCTUnwrap(try store.read(key))).refreshToken, "refresh-2")
    }

    func testARefreshIsSavedEvenIfTheCallerIsCancelled() async throws {
        let session = StubProtocol.session { _ in Thread.sleep(forTimeInterval: 0.3); return (200, Self.freshTokens) }
        let store = try store(expiresIn: -1)
        let task = Task { try await auth(store, session).accessToken() }
        try await Task.sleep(nanoseconds: 100_000_000)
        task.cancel()
        _ = try? await task.value
        XCTAssertEqual(try BoatTokens(secret: XCTUnwrap(try store.read(key))).refreshToken, "refresh-2")
    }

    func testARejectedTokenIsRefreshedAndTheCallRetried() async throws {
        let session = StubProtocol.session { call in
            if call.url.path.hasSuffix("/token") { return (200, Self.freshTokens) }
            return call.headers["Authorization"] == "Bearer new"
                ? (200, Self.sandbox("ready")) : (401, Self.failure("unauthorized"))
        }
        let instance = try await provider(try store(), session).instance(id: "bx_23456789")
        XCTAssertEqual(instance?.state, .running)
    }

    func testADroppedConnectionAsksTheUserToSignInAgain() async throws {
        let session = StubProtocol.session { _ in (400, #"{"error":"invalid_grant"}"#) }
        do {
            _ = try await auth(try store(expiresIn: -1), session).accessToken()
            XCTFail("expected an error")
        } catch BoatError.signInExpired {}
    }

    func testAnUntickedPermissionIsNamed() async throws {
        let session = StubProtocol.session { _ in
            (200, #"{"access_token":"a","refresh_token":"r","expires_in":3600,"scope":"account.read sandbox.create sandbox.read sandbox.stop sandbox.resume sandbox.delete"}"#)
        }
        do {
            _ = try await BoatOAuth(session: session).refresh(
                BoatTokens(accessToken: "a", refreshToken: "r", expiresAt: Date()))
            XCTFail("expected an error")
        } catch BoatError.missingScopes(let missing) {
            // sandbox.delete covers sandbox.delete-own.
            XCTAssertEqual(missing, ["ssh"])
        }
    }

    // MARK: - Sandboxes

    func testCreateTurnsAutoStopOffAndIsSafeToRetry() async throws {
        let session = StubProtocol.session { _ in
            StubProtocol.calls.count == 1 ? (409, Self.failure("idempotency_in_progress"))
                : (202, Self.sandbox("provisioning"))
        }
        let created = try await provider(try store(), session).createInstance(request)
        XCTAssertEqual(created.id, "bx_23456789")
        XCTAssertEqual(created.state, .provisioning)
        XCTAssertNotNil(created.createdAt)
        XCTAssertEqual(StubProtocol.calls.map { $0.headers["Idempotency-Key"] }, ["machine-uuid", "machine-uuid"])

        let body = try XCTUnwrap(JSONSerialization.jsonObject(
            with: Data(StubProtocol.calls[1].body.utf8)) as? [String: Any])
        XCTAssertTrue(body["ttlSeconds"] is NSNull, "leaving it out means a stop after one hour")
        XCTAssertEqual(body["noEnv"] as? Bool, true)
        XCTAssertEqual(body["requireDiskRetention"] as? Bool, true)
    }

    // MARK: - Snapshots

    private func snapshotRequest() -> InstanceRequest {
        InstanceRequest(name: "dev", region: "europe", size: "small", image: "ubuntu-24.04",
                        sshKeyIdentifiers: [], workspaceKey: "machine-uuid", snapshot: "codex-remote-abc")
    }

    func testAMachineStartsFromTheSnapshotWithoutTheAccountsSecrets() async throws {
        let session = StubProtocol.session { _ in (202, Self.sandbox("provisioning")) }
        _ = try await provider(try store(), session).createInstance(snapshotRequest())
        XCTAssertEqual(StubProtocol.calls.count, 1)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(
            with: Data(StubProtocol.calls[0].body.utf8)) as? [String: Any])
        XCTAssertEqual(body["from"] as? String, "codex-remote-abc")
        XCTAssertEqual(body["noEnv"] as? Bool, true)
        XCTAssertTrue(body["ttlSeconds"] is NSNull)
    }

    /// A shortcut must never be the reason a machine cannot be made.
    func testARefusedSnapshotFallsBackToTheStockImage() async throws {
        let session = StubProtocol.session { call in
            call.body.contains("\"from\"") ? (404, Self.failure("snapshot_not_found"))
                : (202, Self.sandbox("provisioning"))
        }
        let created = try await provider(try store(), session).createInstance(snapshotRequest())
        XCTAssertEqual(created.id, "bx_23456789")
        XCTAssertEqual(StubProtocol.calls.count, 2)
        XCTAssertEqual(Set(StubProtocol.calls.map { $0.headers["Idempotency-Key"] }).count, 2,
                       "boat refuses one key with two different bodies")
    }

    func testSnapshotStates() async throws {
        func state(_ status: Int, _ body: String) async throws -> SetupSnapshotState {
            let session = StubProtocol.session { _ in (status, body) }
            return await provider(try store(), session).setupSnapshot(named: "n")
        }
        func saved(_ status: String, _ date: Date) -> String {
            #"{"snapshot":{"name":"n","status":"\#(status)","createdAt":"\#(date.ISO8601Format())"}}"#
        }
        let fresh = try await state(200, saved("ready", Date()))
        let old = try await state(200, saved("ready", Date().addingTimeInterval(-40 * 86400)))
        let saving = try await state(200, saved("saving", Date()))
        let absent = try await state(404, Self.failure("not_found"))
        let forbidden = try await state(403, Self.failure("insufficient_scope"))
        XCTAssertEqual([fresh, old, saving, absent, forbidden],
                       [.ready, .missing, .unavailable, .missing, .unavailable])
    }

    /// Credentials are copied right after this returns, so it has to wait for the copy.
    func testSavingWaitsUntilTheCopyIsComplete() async throws {
        let session = StubProtocol.session { _ in
            (200, #"{"snapshot":{"status":"\#(StubProtocol.calls.count < 4 ? "saving" : "ready")"}}"#)
        }
        try await provider(try store(), session).saveSetupSnapshot(named: "n", instanceID: "bx_1")
        XCTAssertEqual(StubProtocol.calls.map(\.method), ["POST", "GET", "GET", "GET"])
    }

    func testAFailedSaveIsAnError() async throws {
        let session = StubProtocol.session { _ in (200, #"{"snapshot":{"status":"failed","error":"disk"}}"#) }
        do {
            try await provider(try store(), session).saveSetupSnapshot(named: "n", instanceID: "bx_1")
            XCTFail("expected an error")
        } catch { XCTAssertTrue(error.localizedDescription.contains("disk")) }
    }

    /// Logins from before snapshots do not have the permission, and must keep working.
    func testSnapshotPermissionsAreAskedForButNotRequired() async throws {
        let url = BoatOAuth.authorizeURL(redirect: "http://localhost:1/callback", pkce: PKCE())
        XCTAssertTrue(url.absoluteString.contains("snapshot.write"))
        let session = StubProtocol.session { _ in (200, Self.freshTokens) }
        _ = try await BoatOAuth(session: session).refresh(
            BoatTokens(accessToken: "a", refreshToken: "r", expiresAt: Date()))
    }

    func testTheSnapshotNameFollowsWhatIsInstalled() throws {
        let session = StubProtocol.session { _ in (500, "") }
        let pipeline = ProvisionPipeline(provider: provider(try store(), session),
                                         credentials: InMemoryCredentialStore([:]), settings: AppSettings(),
                                         onProgress: { _ in }, onMachineUpdate: { _ in })
        func name(_ label: String, size: String = "small", packages: [String]) -> String {
            pipeline.snapshotName(for: Machine(
                spec: MachineSpec(name: label, accountID: UUID(), providerKind: .boat, region: "europe",
                                  size: size, image: "ubuntu-24.04", extraPackages: packages),
                localPort: 1, sshHostAlias: label, privateKeyPath: "/k"))
        }
        let first = name("a", packages: ["golang", "ffmpeg"])
        XCTAssertEqual(first, name("b", size: "large", packages: ["ffmpeg", "golang"]))
        XCTAssertNotEqual(first, name("a", packages: []))
        XCTAssertNotNil(first.range(of: "^[a-z0-9][a-z0-9-]{0,62}$", options: .regularExpression))
    }

    /// Seen live: apt's last line ended in "\r\n", so the marker after it was missed and no
    /// snapshot was ever saved.
    func testAMarkerIsFoundAfterAptsLineEndings() throws {
        let session = StubProtocol.session { _ in (500, "") }
        let pipeline = ProvisionPipeline(provider: provider(try store(), session),
                                         credentials: InMemoryCredentialStore([:]), settings: AppSettings(),
                                         onProgress: { _ in }, onMachineUpdate: { _ in })
        let output = "Processing triggers for libc-bin (2.39) ...\r\n\(BootstrapScript.installedMarker)=extra packages\n"
        XCTAssertEqual(pipeline.value(named: BootstrapScript.installedMarker, in: output), "extra packages")
    }

    func testOnlySetupSharesItsConnection() {
        XCTAssertFalse(SSHClient(host: "h", privateKeyPath: "/k").sshArguments([]).contains("ControlMaster=auto"))
        let shared = SSHClient(host: "h", privateKeyPath: "/k", reusesConnection: true)
        XCTAssertTrue(shared.sshArguments([]).contains("ControlMaster=auto"))
        XCTAssertFalse(shared.baseOptions.contains("ControlMaster=auto"), "the tunnel uses these")
    }

    func testTheTrialLimitIsExplained() async throws {
        let session = StubProtocol.session { _ in (403, Self.failure("trial_auto_stop_required")) }
        do {
            _ = try await provider(try store(), session).createInstance(request)
            XCTFail("expected an error")
        } catch { XCTAssertTrue(error.localizedDescription.contains("two hours"), error.localizedDescription) }
    }

    func testAnSSHEndpointReplacesTheAddressAndPort() async throws {
        let session = StubProtocol.session { _ in
            (200, Self.sandbox("idle", extra: #","sshEndpoint":"198.51.100.7:22001""#))
        }
        let found = try await provider(try store(), session).instance(id: "bx_23456789")
        let instance = try XCTUnwrap(found)
        XCTAssertEqual(instance.sshAddress, "198.51.100.7")
        XCTAssertEqual(instance.sshPort, 22001)

        var machine = Machine(spec: MachineSpec(name: "m", accountID: UUID(), providerKind: .boat, region: "europe",
                                                size: "default", image: "ubuntu-24.04"),
                              localPort: 1, sshHostAlias: "m", privateKeyPath: "/k")
        machine.adopt(instance)
        XCTAssertEqual(machine.sshPort, 22001)
        XCTAssertTrue(SSHConfigManager.renderHostFile(machines: [machine]).contains("Port 22001"))
    }

    func testDeleteConfirmsTheIDAndToleratesAMissingSandbox() async throws {
        let session = StubProtocol.session { _ in (404, Self.failure("not_found")) }
        try await provider(try store(), session).destroyInstance(id: "bx_23456789")
        XCTAssertEqual(StubProtocol.calls[0].method, "DELETE")
        XCTAssertEqual(StubProtocol.calls[0].headers["X-Ascii-Confirm-Delete"], "bx_23456789")
    }

    func testARefusedDeleteIsNotReportedAsDone() async throws {
        let session = StubProtocol.session { _ in (403, Self.failure("api_key_action_forbidden")) }
        do {
            try await provider(try store(), session).destroyInstance(id: "bx_23456789")
            XCTFail("expected an error")
        } catch HTTPError.status(403, _, _) {}
    }

    /// A create whose answer was lost leaves a billable sandbox and no id for it.
    func testCleanupFindsASandboxByItsMachineLabel() async throws {
        let session = StubProtocol.session { call in
            call.method == "DELETE" ? (202, "{}")
                : (200, #"{"sandboxes":[{"id":"bx_23456789","state":"ready"}],"pageInfo":{"hasMore":false}}"#)
        }
        try await provider(try store(), session).destroyInstance(id: "machine-uuid")
        XCTAssertEqual(StubProtocol.calls.map(\.method), ["GET", "DELETE"])
        XCTAssertTrue(StubProtocol.calls[0].url.query?.contains("codex-remote-machine%3Dmachine-uuid") == true
                      || StubProtocol.calls[0].url.query?.contains("codex-remote-machine=machine-uuid") == true)
    }

    func testSizesFollowThePlanAndItsPrice() async throws {
        let session = StubProtocol.session { _ in (200, """
            {"canStart":true,"overagePrices":{"vmHourDollars":0.036},"machineTypes":[
             {"type":"small","available":true},{"type":"default","available":true},
             {"type":"large","available":true},{"type":"xlarge","available":false}]}
            """) }
        let capabilities = try await provider(try store(), session).capabilities()
        XCTAssertEqual(capabilities.sizes.map(\.slug), ["small", "default", "large"])
        XCTAssertEqual(capabilities.recommendedSize, "default")
        XCTAssertEqual(try XCTUnwrap(capabilities.sizes[1].monthlyPrice), 26.28, accuracy: 0.001)
    }

    func testStateMapping() {
        XCTAssertEqual(BoatProvider.mapState("cloning"), .provisioning)
        XCTAssertEqual(BoatProvider.mapState("idle"), .running)
        XCTAssertEqual(BoatProvider.mapState("archiving"), .stopping)
        XCTAssertEqual(BoatProvider.mapState("archived"), .stopped)
        XCTAssertEqual(BoatProvider.mapState("cancelled"), .deleted)
        XCTAssertEqual(BoatProvider.mapState("something-new"), .unknown)
    }

    func testAPinnedHostKeyIsOneCleanLine() {
        XCTAssertEqual(SSHConfigManager.knownHostsLine("ssh-ed25519 AAAA note\n", address: "203.0.113.1", port: 22),
                       "203.0.113.1 ssh-ed25519 AAAA")
        XCTAssertEqual(SSHConfigManager.knownHostsLine("ssh-ed25519 AAAA", address: "203.0.113.1", port: 22001),
                       "[203.0.113.1]:22001 ssh-ed25519 AAAA")
        XCTAssertNil(SSHConfigManager.knownHostsLine("garbage", address: "203.0.113.1", port: 22))
    }
}

final class OAuthLoopbackTests: XCTestCase {
    private func reply(_ target: String) -> OAuthLoopback.Reply {
        OAuthLoopback.reply(toRequestLine: "GET \(target) HTTP/1.1", path: "/callback",
                            state: "s", issuer: "https://boat.dev")
    }

    func testOnlyTheExpectedRedirectCounts() {
        XCTAssertEqual(reply("/callback?code=a%2Bb&state=s&iss=https%3A%2F%2Fboat.dev"), .code("a+b"))
        XCTAssertEqual(reply("/callback?code=a&state=wrong"), .ignore)
        XCTAssertEqual(reply("/callback?error=access_denied"), .ignore)
        XCTAssertEqual(reply("/favicon.ico?code=a&state=s"), .ignore)
        XCTAssertEqual(reply("/callback?error=access_denied&state=s"), .failure(.cancelledInBrowser))
        guard case .failure = reply("/callback?code=a&state=s&iss=https%3A%2F%2Fevil.example") else {
            return XCTFail("a code from another issuer must be refused")
        }
    }

    /// `localhost` can resolve to either address, depending on the browser.
    func testListensOnBothLoopbackAddresses() async throws {
        for host in ["127.0.0.1", "[::1]"] {
            let loopback = try OAuthLoopback(path: "/callback", state: "s", issuer: "https://boat.dev")
            defer { loopback.stop() }
            let port = try await loopback.start()
            let base = "http://\(host):\(port)"
            let (_, stray) = try await URLSession.shared.data(from: URL(string: "\(base)/callback?code=x&state=no")!)
            XCTAssertEqual((stray as? HTTPURLResponse)?.statusCode, 404)
            let (_, good) = try await URLSession.shared.data(from: URL(string: "\(base)/callback?code=abc&state=s")!)
            XCTAssertEqual((good as? HTTPURLResponse)?.statusCode, 200)
            let code = try await loopback.code(timeout: 5)
            XCTAssertEqual(code, "abc")
        }
    }

    func testCancellingStopsTheWait() async throws {
        let loopback = try OAuthLoopback(path: "/callback", state: "s", issuer: "https://boat.dev")
        defer { loopback.stop() }
        _ = try await loopback.start()
        let task = Task { try await loopback.code(timeout: 60) }
        task.cancel()
        do { _ = try await task.value; XCTFail("expected cancellation") } catch is CancellationError {}
    }
}
