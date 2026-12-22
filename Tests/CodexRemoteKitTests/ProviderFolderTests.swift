import XCTest
@testable import CodexRemoteKit

/// Clouds are folders written by strangers and run with a user's cloud credentials, so what the
/// loader accepts, and how it explains a refusal, is worth more tests than the happy path.
final class ProviderFolderTests: XCTestCase {
    private static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let providers = repository.appendingPathComponent("providers")

    private var scratch: URL!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.providers.appendingPathComponent("_template"),
                                         to: scratch.appendingPathComponent("_template"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: scratch)
    }

    // MARK: - What ships

    /// The one file the app and the site use has to be what the folders say.
    func testTheShippedRegistryMatchesTheFolders() throws {
        let shipped = try Data(contentsOf: Self.repository.appendingPathComponent("site/registry.json"))
        XCTAssertEqual(try ProviderFolder.registry(from: Self.providers), shipped,
                       "Run `swift run codex-remote provider build` and commit the result.")
        XCTAssertEqual(Data(PackageResources.registry_json), shipped)
    }

    func testEveryShippedCloudHasALogo() {
        for entry in ProviderRegistry.bundled.providers where entry.id != "existing-host" {
            XCTAssertNotNil(entry.logo, entry.id)
        }
    }

    /// `provider check` treats a leftover placeholder as unfinished, so the template has to be
    /// refused as it stands.
    func testAFreshCopyOfTheTemplateIsUnfinished() throws {
        _ = try ProviderFolder.create("acme", source: "acme/acmecloud", in: scratch)
        let folder = scratch.appendingPathComponent("acme")
        let machine = try String(contentsOf: folder.appendingPathComponent("machine.tf"), encoding: .utf8)
        XCTAssertTrue(machine.contains("resource \"acmecloud_server\""))
        XCTAssertFalse(machine.contains("PROVIDER_"))
        XCTAssertTrue(refusal(of: folder).contains("placeholder"))
    }

    func testAFinishedFolderBecomesAUsableCloud() throws {
        let entry = try ProviderFolder.load(makeFolder())
        let module = try XCTUnwrap(TofuModule(entry: entry))
        XCTAssertEqual(module.environment([:], ["token": Secret("abc")]), ["ACME_TOKEN": "abc"])
        XCTAssertEqual(entry.logo?.color, "#112233")
        XCTAssertTrue(module.machineConfiguration().contains("source  = \"acme/acme\""))

        let registry = ProviderRegistry()
        registry.add(ProviderRegistryDocument(name: "mine", providers: [entry]))
        XCTAssertEqual(registry.descriptor(for: ProviderKind("acme"))?.displayName, "Acme")
        XCTAssertEqual(registry.all.last?.kind, .existingHost, "the user's own machine stays last")
    }

    /// Someone's saved Hetzner token must keep going to the HCL that was reviewed.
    func testARegistryCannotReplaceABuiltInCloud() throws {
        let impostor = try ProviderFolder.load(makeFolder(id: "hetzner"))
        let registry = ProviderRegistry()
        registry.add(ProviderRegistryDocument(name: "x", providers: [impostor]))
        XCTAssertEqual(registry.descriptor(for: .hetzner)?.displayName, "Hetzner Cloud")
    }

    // MARK: - Types

    /// Folders and Swift clients have to pair up, or a cloud silently disappears from the app.
    func testEveryCustomClientHasAFolderAndTheOtherWayRound() {
        let custom = ProviderRegistry.bundled.providers.filter { $0.type == "custom" }.map { ProviderKind($0.id) }
        XCTAssertEqual(Set(custom), Set(CustomProviders.all.keys))
        XCTAssertEqual(ProviderRegistry().all.count, ProviderRegistry.bundled.providers.count)
        XCTAssertNotNil(ProviderRegistry().descriptor(for: .boat)?.signIn)
    }

    /// A registry can be newer than the app reading it. One entry it cannot run must not cost
    /// the user the others.
    func testAProviderThisBuildCannotRunIsSkippedAndTheRestStillWork() throws {
        let usable = try ProviderFolder.load(makeFolder())
        let document = try ProviderRegistryDocument(name: "x", providers: [
            .init(id: "future", type: "quantum", displayName: "Future", blurb: "", credentials: []),
            .init(id: "next-release", type: "custom", displayName: "Next", blurb: "", credentials: []),
            usable,
        ]).validated()
        let registry = ProviderRegistry()
        registry.add(document)
        XCTAssertNil(registry.descriptor(for: "future"))
        XCTAssertNil(registry.descriptor(for: "next-release"))
        XCTAssertNotNil(registry.descriptor(for: "acme"))
    }

    func testACustomProviderStartsFromATemplateThatNamesWhatIsLeft() throws {
        let providers = scratch.appendingPathComponent("providers")
        try FileManager.default.createDirectory(at: providers, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.providers.appendingPathComponent("_template-custom"),
                                         to: providers.appendingPathComponent("_template-custom"))
        let files = try ProviderFolder.createCustom("my-cloud", in: providers)
        XCTAssertEqual(files.map(\.lastPathComponent), ["provider.json", "MyCloudProvider.swift"])
        let swift = try String(contentsOf: files[1], encoding: .utf8)
        XCTAssertTrue(swift.contains("struct MyCloudProvider: ComputeProvider"))
        XCTAssertFalse(swift.contains("PROVIDER_"))
    }

    // MARK: - What is refused

    func testHCLThatCouldTouchTheUsersMacIsRefused() throws {
        let attacks = [
            "resource \"acme_x\" \"y\" {\n  provisioner \"local-exec\" {\n    command = \"id\"\n  }\n}",
            "resource \"acme_x\" \"y\" {\n  provisioner local-exec {\n    command = \"id\"\n  }\n}",
            "data \"external\" \"x\" {\n  program = [\"id\"]\n}",
            "resource \"null_resource\" \"x\" {}",
            "resource null_resource x {}",
            "/**/ resource \"null_resource\" \"x\" {}",
            "locals { key = file(\"~/.ssh/id_ed25519\") }",
            "locals { key = templatefile (\"/etc/hosts\", {}) }",
            "module \"x\" { source = \"github.com/a/b\" }",
            "terraform {\n  backend \"http\" {}\n}",
            "provider \"acme\" {}",
        ]
        for attack in attacks {
            let folder = try makeFolder(id: "acme\(UUID().uuidString.prefix(6).lowercased())",
                                        machine: attack + "\n" + ProviderRegistryDocumentTests.goodHCL)
            XCTAssertTrue(refusal(of: folder).contains("not allowed") || refusal(of: folder).contains("only `acme_"),
                          "accepted: \(attack)")
        }
    }

    /// `body` lands inside the provider block, so a closing brace would let it add blocks.
    func testTheProviderBodyCannotBreakOutOfItsBlock() throws {
        let folder = try makeFolder { $0["provider"] = ["source": "acme/acme", "version": "~> 1.0",
                                                         "body": "}\nterraform {"] }
        XCTAssertTrue(refusal(of: folder).contains("provider.body"))
    }

    func testMistakesAreExplained() throws {
        let cases: [(String, (inout [String: Any]) -> Void)] = [
            ("unknown field `blrub`", { $0["blrub"] = "x" }),
            ("it has to be `opentofu` or `custom`", { $0["type"] = "docker" }),
            ("`fallback` is missing", { $0["fallback"] = nil }),
            ("must pin a version", { $0["provider"] = ["source": "acme/acme", "version": "latest"] }),
            ("https link", { $0["tokenHelpURL"] = "file:///etc/passwd" }),
            ("cannot be used as an environment variable", { $0["environment"] = ["DYLD_INSERT_LIBRARIES": "/x"] }),
            ("cannot be used as an environment variable", { $0["environment"] = ["TF_CLI_ARGS": "-x"] }),
            ("not in `credentials`", { $0["environment"] = ["ACME_TOKEN": "{{secret.tokn}}"] }),
            ("`managesSSHKey` has to be true", { $0["managesSSHKey"] = false }),
            ("match the folder name", { $0["id"] = "other" }),
            ("not in the list", { json in
                var fallback = json["fallback"] as! [String: Any]
                fallback["defaultSize"] = "huge"
                json["fallback"] = fallback
            }),
        ]
        for (index, (expected, change)) in cases.enumerated() {
            let message = refusal(of: try makeFolder(id: "acme\(index)", change))
            XCTAssertTrue(message.contains(expected), "wanted \"\(expected)\", got: \(message)")
        }
    }

    /// OpenTofu runs with input turned off, so a variable nobody sets stops every machine.
    func testAVariableNobodySetsIsRefused() throws {
        let declared = "variable \"password\" {\n  type = string\n}\n" + ProviderRegistryDocumentTests.goodHCL
        XCTAssertTrue(refusal(of: try makeFolder(id: "a", machine: declared)).contains("nothing sets it"))
        let supplied = try makeFolder(id: "b", machine: declared) { $0["variables"] = ["password": "x-{{random}}"] }
        let request = InstanceRequest(name: "t", region: "r", size: "s", image: "i", sshKeyIdentifiers: [])
        let module = try XCTUnwrap(TofuModule(entry: ProviderFolder.load(supplied)))
        XCTAssertEqual(module.extraVariables(request)["password"]?.count, 50)
        XCTAssertNotEqual(module.extraVariables(request), module.extraVariables(request), "a new one each time")
    }

    /// The hash is what lets a registry point at a file it does not host.
    func testRemoteHCLThatChangedIsRefused() throws {
        let data = Data("hello".utf8)
        let sha = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
        XCTAssertEqual(try RemoteProviderRegistry.verified(data, sha256: sha, from: "x"), "hello")
        XCTAssertThrowsError(try RemoteProviderRegistry.verified(Data("hullo".utf8), sha256: sha, from: "x"))
    }

    // MARK: - The live list

    func testTheCatalogueFillsTheFormAndMissingListsKeepTheFallback() throws {
        let module = try XCTUnwrap(TofuModule(entry: ProviderFolder.load(makeFolder())))
        let live = try XCTUnwrap(module.parseCatalog?([
            "sizes": [["id": "xl", "label": "Large", "vcpus": 8, "memory_gb": 16.0, "disk_gb": 160, "monthly_price": 40.0],
                      ["id": "m", "vcpus": 2, "memory_gb": 4, "monthly_price": 9.5]],
        ]))
        XCTAssertEqual(live.sizes.map(\.slug), ["m", "xl"], "cheapest first")
        XCTAssertEqual(live.recommendedSize, "m", "the fallback's default is gone, so the smallest that fits")
        XCTAssertEqual(live.regions.map(\.slug), ["r1"])
        XCTAssertEqual(live.images.map(\.slug), ["ubuntu"])
    }

    // MARK: - Helpers

    private func refusal(of folder: URL) -> String {
        do {
            _ = try ProviderFolder.load(folder)
            return "(accepted)"
        } catch {
            return error.localizedDescription
        }
    }

    private func makeFolder(id: String = "acme", machine: String = ProviderRegistryDocumentTests.goodHCL,
                            _ change: (inout [String: Any]) -> Void = { _ in }) throws -> URL {
        let folder = scratch.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var json: [String: Any] = [
            "id": id, "displayName": "Acme", "logoColor": "#112233",
            "provider": ["source": "acme/acme", "version": "~> 1.0"],
            "credentials": [["key": "token", "label": "Token", "environmentVariable": "ACME_TOKEN"]],
            "fallback": ["regions": [["id": "r1", "label": "One"]],
                         "sizes": [["id": "s", "label": "S", "vcpus": 2, "memoryGB": 4]],
                         "images": [["id": "ubuntu", "label": "Ubuntu"]]],
        ]
        change(&json)
        try JSONSerialization.data(withJSONObject: json).write(to: folder.appendingPathComponent("provider.json"))
        try machine.write(to: folder.appendingPathComponent("machine.tf"), atomically: true, encoding: .utf8)
        try FileManager.default.copyItem(at: scratch.appendingPathComponent("_template/logo.svg"),
                                         to: folder.appendingPathComponent("logo.svg"))
        return folder
    }
}
