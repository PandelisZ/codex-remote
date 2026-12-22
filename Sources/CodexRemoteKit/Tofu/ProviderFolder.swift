import Foundation

/// A cloud as its author writes it: a folder in `providers/`.
///
///     providers/acme/
///       provider.json   what it is called, what to ask for, and what to offer
///       machine.tf      creates one machine (only for the `opentofu` type)
///       catalog.tf      optional: reads live regions, sizes and prices
///       logo.svg        optional: one colour
///
/// A `custom` provider has no `.tf` files; its Swift client is listed in `CustomProviders`.
///
/// `codex-remote provider build` compiles every folder into `site/registry.json`.
public enum ProviderFolder {
    public struct Problem: LocalizedError {
        public let message: String
        public init(message: String) { self.message = message }
        public var errorDescription: String? { message }
    }

    /// Reads and checks one folder.
    public static func load(_ folder: URL) throws -> ProviderRegistryDocument.Entry {
        let id = folder.lastPathComponent
        func fail(_ message: String) -> Problem { Problem(message: "providers/\(id): \(message)") }
        func read(_ name: String) throws -> String? {
            let url = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return try String(contentsOf: url, encoding: .utf8)
        }

        guard let manifest = try read("provider.json") else { throw fail("provider.json is missing") }
        var machine = try read("machine.tf")
        var catalog = try read("catalog.tf")
        let logo = try read("logo.svg")

        for (name, text) in [("provider.json", manifest), ("machine.tf", machine ?? ""), ("catalog.tf", catalog ?? "")] {
            for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where line.contains("TODO") || line.contains("PROVIDER_") {
                throw fail("\(name) line \(index + 1) still has a placeholder to fill in: \(line.trimmingCharacters(in: .whitespaces))")
            }
        }

        var json: [String: Any]
        do {
            json = try JSONSerialization.jsonObject(with: Data(manifest.utf8)) as? [String: Any] ?? [:]
        } catch {
            throw fail("provider.json is not valid JSON: \((error as NSError).userInfo[NSDebugDescriptionErrorKey] ?? error.localizedDescription)")
        }
        // A misspelt optional field would otherwise be ignored without a word.
        let known: Set = ["$schema", "id", "type", "displayName", "blurb", "tokenHelpURL", "logoColor", "sshUser",
                          "managesSSHKey", "provider", "credentials", "environment", "variables", "fallback"]
        if let unknown = json.keys.sorted().first(where: { !known.contains($0) }) {
            throw fail("provider.json has an unknown field `\(unknown)`")
        }
        guard json["id"] as? String == id else {
            throw fail("`id` in provider.json has to match the folder name")
        }

        let typeName = json["type"] as? String ?? ProviderType.openTofu.rawValue
        switch ProviderType(rawValue: typeName) {
        case .openTofu:
            if machine == nil { throw fail("machine.tf is missing") }
        case .custom:
            if machine != nil || catalog != nil { throw fail("a custom provider has no .tf files") }
            if CustomProviders.all[ProviderKind(id)] == nil {
                throw fail("no Swift client is listed for it; add it to Sources/CodexRemoteKit/Providers/CustomProviders.swift and rebuild")
            }
        case nil:
            let types = ProviderType.allCases.map { "`\($0.rawValue)`" }.joined(separator: " or ")
            throw fail("`type` is `\(typeName)`; it has to be \(types)")
        }

        while machine?.hasSuffix("\n") == true { machine?.removeLast() }
        while catalog?.hasSuffix("\n") == true { catalog?.removeLast() }
        json["machineHCL"] = machine
        json["catalogHCL"] = catalog
        if let logo {
            guard let viewBox = logo.firstMatch(of: /viewBox="([^"]+)"/)?.1 else {
                throw fail("logo.svg has no viewBox")
            }
            let paths = logo.matches(of: /<path\b[^>]*?\sd="([^"]+)"/).map { String($0.1) }
            guard !paths.isEmpty, logo.firstMatch(of: /<(circle|rect|polygon|image|text|use|g)\b[^>]*(transform|points|href|\/>)/) == nil else {
                throw fail("logo.svg has to be made of plain <path> elements; https://simpleicons.org has most logos in that form")
            }
            guard let color = json["logoColor"] as? String else {
                throw fail("logo.svg needs a `logoColor` in provider.json")
            }
            json["logo"] = ["color": color, "viewBox": String(viewBox), "path": paths.joined(separator: " ")]
        }

        let entry: ProviderRegistryDocument.Entry
        do {
            entry = try JSONDecoder().decode(ProviderRegistryDocument.Entry.self,
                                             from: JSONSerialization.data(withJSONObject: json))
        } catch let DecodingError.keyNotFound(key, context) {
            let path = (context.codingPath + [key]).map { $0.intValue.map(String.init) ?? $0.stringValue }
            throw fail("provider.json is missing `\(path.joined(separator: "."))`")
        } catch let DecodingError.typeMismatch(_, context) {
            let path = context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }
            throw fail("provider.json: `\(path.joined(separator: "."))` has the wrong type")
        }
        if let problem = entry.problem() { throw fail(problem) }
        return entry
    }

    /// Every folder in `providers/`, in name order so two people adding clouds rarely collide.
    public static func ids(in providers: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(at: providers, includingPropertiesForKeys: [.isDirectoryKey])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(\.lastPathComponent)
            .filter { !$0.hasPrefix("_") && !$0.hasPrefix(".") }
            .sorted()
    }

    /// The registry file for every folder. The output is stable, so a rebuild that changes
    /// nothing leaves the file alone.
    public static func registry(from providers: URL) throws -> Data {
        let entries = try ids(in: providers).map { try load(providers.appendingPathComponent($0)) }
        let document = try ProviderRegistryDocument(
            name: "Codex Remote providers", homepage: "https://github.com/PandelisZ/codex-remote",
            providers: entries).validated()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document) + Data("\n".utf8)
    }

    /// Copies the OpenTofu template into a new folder.
    public static func create(_ id: String, source: String, in providers: URL) throws -> [URL] {
        guard source.wholeMatch(of: /[A-Za-z0-9._-]+\/[A-Za-z0-9._-]+/) != nil else {
            throw Problem(message: "\"\(source)\" is not an OpenTofu provider; it should look like hetznercloud/hcloud. Find yours at https://search.opentofu.org/providers")
        }
        let folder = try copyTemplate("_template", to: id, in: providers)
        let files = ["provider.json", "machine.tf"].map(folder.appendingPathComponent)
        try fill(files, ["PROVIDER_ID": id, "PROVIDER_SOURCE": source,
                         "PROVIDER_NAME": String(source.split(separator: "/")[1])])
        return files
    }

    /// Copies the custom template: a folder here, and a Swift file to fill in.
    public static func createCustom(_ id: String, in providers: URL) throws -> [URL] {
        let folder = try copyTemplate("_template-custom", to: id, in: providers)
        let name = id.split(separator: "-").map(\.capitalized).joined()
        let sources = providers.deletingLastPathComponent()
            .appendingPathComponent("Sources/CodexRemoteKit/Providers/\(name)", isDirectory: true)
        let swift = sources.appendingPathComponent("\(name)Provider.swift")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: folder.appendingPathComponent("Provider.swift.template"), to: swift)
        let files = [folder.appendingPathComponent("provider.json"), swift]
        try fill(files, ["PROVIDER_ID": id, "PROVIDER_TYPE_NAME": name])
        return files
    }

    private static func copyTemplate(_ template: String, to id: String, in providers: URL) throws -> URL {
        // Letter first, because a custom provider's id becomes a Swift type name.
        guard id.wholeMatch(of: /[a-z][a-z0-9-]*/) != nil else {
            throw Problem(message: "\"\(id)\" is not a usable id: use lowercase letters, digits and dashes, starting with a letter")
        }
        let folder = providers.appendingPathComponent(id, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: folder.path) else {
            throw Problem(message: "providers/\(id) already exists")
        }
        try FileManager.default.copyItem(at: providers.appendingPathComponent(template), to: folder)
        return folder
    }

    private static func fill(_ files: [URL], _ values: [String: String]) throws {
        for file in files {
            var text = try String(contentsOf: file, encoding: .utf8)
            for (placeholder, value) in values { text = text.replacingOccurrences(of: placeholder, with: value) }
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
    }
}
