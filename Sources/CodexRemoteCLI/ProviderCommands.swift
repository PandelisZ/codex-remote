import CodexRemoteKit
import Foundation

/// `codex-remote provider new|check|build`: what someone adding a cloud uses, from a checkout.
enum ProviderCommands {
    static let usage = """
    usage: codex-remote provider new <id> --source <namespace/name>   a cloud OpenTofu supports
           codex-remote provider new <id> --type custom               anything else, in Swift
           codex-remote provider check [<id> ...] [--offline]
           codex-remote provider build [--check]
    """

    static func run(_ args: Args) async {
        // `--offline aws` would otherwise read as a flag with a value.
        let ids = Array(args.positional.dropFirst()) + args.values("offline").filter { $0 != "true" }
        do {
            switch args.positional.first {
            case "new":
                guard let id = ids.first else { fail(usage) }
                let root = try providersFolder()
                let isCustom = args.value("type") == ProviderType.custom.rawValue
                let files: [URL]
                if isCustom {
                    files = try ProviderFolder.createCustom(id, in: root)
                } else if let source = args.value("source") {
                    files = try ProviderFolder.create(id, source: source, in: root)
                } else {
                    fail(usage)
                }
                let base = root.deletingLastPathComponent().path + "/"
                print("✓ Created providers/\(id)\n\nFill in the TODOs in:")
                for file in files { print("  \(file.path.replacingOccurrences(of: base, with: ""))") }
                if isCustom { print("and list it in Sources/CodexRemoteKit/Providers/CustomProviders.swift.") }
                print("""

                Swap providers/\(id)/logo.svg for its own mark (https://simpleicons.org), then check your work:

                  swift run codex-remote provider check \(id)
                """)

            case "check":
                try await check(ids, offline: args.bool("offline"))

            case "build":
                let root = try providersFolder()
                let output = root.deletingLastPathComponent().appendingPathComponent("site/registry.json")
                let fresh = try ProviderFolder.registry(from: root)
                if (try? Data(contentsOf: output)) == fresh {
                    print("✓ site/registry.json is up to date")
                } else if args.bool("check") {
                    fail("site/registry.json does not match providers/. Run `swift run codex-remote provider build` and commit the result.")
                } else {
                    try fresh.write(to: output, options: .atomic)
                    print("✓ Wrote site/registry.json (\(try ProviderFolder.ids(in: root).count) clouds)")
                }

            default:
                fail(usage)
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private static func check(_ requested: [String], offline: Bool) async throws {
        let root = try providersFolder()
        let ids = requested.isEmpty ? try ProviderFolder.ids(in: root) : requested
        var modules: [TofuModule] = []
        var failures = 0
        for id in ids {
            do {
                let entry = try ProviderFolder.load(root.appendingPathComponent(id))
                if let module = TofuModule(entry: entry) { modules.append(module) }
                print("✓ \(id): complete (\(entry.type))")
            } catch {
                failures += 1
                print("✗ \(error.localizedDescription)")
            }
        }
        if !offline, !modules.isEmpty {
            print("\nChecking against each cloud's own schema. This downloads its OpenTofu plugin and creates nothing.")
            for report in await TofuValidator.validateAll(modules: modules) {
                print("\(report.passed ? "✓" : "✗") \(report.kind.rawValue): \(report.target == "catalogue" ? "catalog.tf" : "machine.tf")")
                guard !report.passed else { continue }
                failures += 1
                for line in (report.detail ?? "").split(separator: "\n").prefix(12) { print("    \(line)") }
            }
        }
        if failures > 0 { fail("\(failures) problem\(failures == 1 ? "" : "s") to fix") }
        print("\nAll good. Run `swift run codex-remote provider build` and commit the result.")
    }

    /// `providers/` in this checkout, from anywhere inside it.
    private static func providersFolder() throws -> URL {
        var folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        while folder.path != "/" {
            let candidate = folder.appendingPathComponent("providers", isDirectory: true)
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("_template").path) {
                return candidate
            }
            folder.deleteLastPathComponent()
        }
        throw ProviderFolder.Problem(message: "run this inside a checkout of codex-remote: there is no providers folder here")
    }
}
