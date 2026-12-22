import Foundation

/// What a provider's HCL may contain.
///
/// OpenTofu runs on this Mac, and HCL can do far more than describe a server: a `provisioner`
/// runs shell commands, `file()` reads anything the user can read, and a `module` pulls in code
/// nobody reviewed. None of that is needed to create one machine, so it is refused rather than
/// left for a reviewer to spot.
enum HCLRules {
    /// The first thing wrong with `hcl`, or nil. `provider` is the name its resources start with.
    static func problem(in hcl: String, provider: String) -> String? {
        if hcl.contains("/*") {
            return "`/* */` comments are not allowed; use `#`"
        }
        let code = hcl.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.drop(while: \.isWhitespace).hasPrefix("#") }
            .joined(separator: "\n")
        if code.firstMatch(of: /\b(provisioner|local-exec|remote-exec)\b/) != nil {
            return "provisioners are not allowed, because they run commands on the user's Mac"
        }
        if let match = code.firstMatch(of: /(?m)^[\s}]*(terraform|provider|module|import|removed|moved|check|ephemeral)\b\s*["{A-Za-z]/) {
            return "a `\(match.1)` block is not allowed; only variable, locals, data, resource and output blocks are"
        }
        if let match = code.firstMatch(of: /\b(file|filebase64|fileexists|fileset|filemd5|filesha1|filesha256|filesha512|filebase64sha256|filebase64sha512|templatefile|pathexpand)\s*\(/) {
            return "`\(match.1)()` is not allowed, because it reads files on the user's Mac"
        }
        for match in code.matches(of: /(?m)^[\s}]*(resource|data)\s+"?([A-Za-z0-9_-]+)/) {
            let type = String(match.2)
            guard type == provider || type.hasPrefix(provider + "_") else {
                return "`\(type)` belongs to another OpenTofu provider; only `\(provider)_…` types are allowed"
            }
        }
        return nil
    }
}

extension ProviderRegistryDocument.Entry {
    public static let requiredOutputs = ["instance_id", "instance_name", "public_ipv4",
                                         "public_ipv6", "private_ipv4", "state"]

    /// The first thing wrong with this entry, in words its author can act on.
    ///
    /// Checked before anything is offered in the UI, so a mistake is explained here rather than
    /// halfway through creating a server. Several values end up inside generated HCL, a file
    /// path or a process environment, so their shape is a safety check and not tidiness.
    func problem() -> String? {
        if id.wholeMatch(of: /[a-z0-9][a-z0-9-]*/) == nil {
            return "`id` must be lowercase letters, digits and dashes"
        }
        if displayName.trimmingCharacters(in: .whitespaces).isEmpty { return "`displayName` is empty" }
        if let problem = commonProblem() { return problem }
        // An unknown type is skipped when it is used, so there is nothing to hold it to here.
        guard type == ProviderType.openTofu.rawValue else { return nil }

        guard let provider else { return "`provider` is missing: name the OpenTofu provider to use" }
        guard let machineHCL else { return "there is no HCL that creates a machine" }
        guard let fallback else { return "`fallback` is missing: list some regions, sizes and images" }
        if provider.source.wholeMatch(of: /[A-Za-z0-9._-]+(\/[A-Za-z0-9._-]+){1,2}/) == nil {
            return "`provider.source` must look like `hetznercloud/hcloud`"
        }
        if provider.version.wholeMatch(of: /[~<>=! ]*[0-9]+(\.[0-9]+)*([, ~<>=!]+[0-9]+(\.[0-9]+)*)*/) == nil {
            return "`provider.version` must pin a version, such as `~> 1.48`, so a machine built today matches one built next month"
        }
        if !managesSSHKey, !ProviderRegistry.nativeClouds.contains(ProviderKind(id)) {
            return "`managesSSHKey` has to be true: create the SSH key in machine.tf from `var.ssh_public_key`"
        }
        if fallback.regions.isEmpty || fallback.sizes.isEmpty || fallback.images.isEmpty {
            return "`fallback` needs at least one region, size and image; they fill the form when the live list cannot be read"
        }
        if let vague = fallback.sizes.first(where: { ($0.vcpus ?? 0) <= 0 || ($0.memoryGB ?? 0) <= 0 }) {
            return "size `\(vague.id)` needs `vcpus` and `memoryGB`"
        }
        for (name, value, options) in [("defaultRegion", fallback.defaultRegion, fallback.regions),
                                       ("defaultSize", fallback.defaultSize, fallback.sizes),
                                       ("defaultImage", fallback.defaultImage, fallback.images)] {
            if let value, !options.contains(where: { $0.id == value }) {
                return "`\(name)` is `\(value)`, which is not in the list"
            }
        }

        // Remote HCL is checked once it has been fetched and matched against its hash.
        if let machine = machineHCL.inlineText {
            for output in Self.requiredOutputs
            where try! machine.firstMatch(of: Regex("output\\s+\"\(output)\"")) == nil {
                return "machine.tf has no `\(output)` output; use \"\" if this cloud does not have one"
            }
        }
        for (file, text) in [("machine.tf", machineHCL.inlineText), ("catalog.tf", catalogHCL?.inlineText),
                             ("provider.body", provider.body)] {
            if let text, let problem = HCLRules.problem(in: text, provider: provider.name) {
                return "\(file): \(problem)"
            }
        }
        for match in (machineHCL.inlineText ?? "").matches(of: /(?ms)^variable\s+"([^"]+)"\s*\{(.*?)\}/) {
            let name = String(match.1)
            let hasValue = variables[name] != nil || environment["TF_VAR_\(name)"] != nil
            if !hasValue, match.2.firstMatch(of: /\bdefault\s*=/) == nil {
                return "machine.tf declares `\(name)` but nothing sets it; add it to `variables`, or to `environment` as `TF_VAR_\(name)`"
            }
        }
        if let catalog = catalogHCL?.inlineText,
           catalog.firstMatch(of: /(?m)^[\s}]*resource\b/) != nil {
            return "catalog.tf: it may only read; `resource` blocks belong in machine.tf"
        }
        return nil
    }
}

private extension ProviderRegistryDocument.Entry {
    /// Rules for every type.
    func commonProblem() -> String? {
        if let tokenHelpURL, URL(string: tokenHelpURL)?.scheme != "https" {
            return "`tokenHelpURL` must be an https link"
        }
        if sshUser.wholeMatch(of: /[a-z_][a-z0-9_-]*/) == nil { return "`sshUser` is not a login name" }
        for name in Array(environment.keys) + credentials.compactMap(\.environmentVariable) {
            let reserved = name.hasPrefix("TF_") && !name.hasPrefix("TF_VAR_")
            if name.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) == nil || reserved || name.hasPrefix("DYLD_")
                || name.hasPrefix("LD_") || ["PATH", "HOME", "SHELL", "TMPDIR"].contains(name) {
                return "`\(name)` cannot be used as an environment variable here"
            }
        }
        if let empty = environment.first(where: { $0.value.isEmpty }) {
            return "environment variable `\(empty.key)` has an empty template"
        }
        let known = Set(credentials.map(\.key))
        for template in Array(environment.values) + Array(variables.values) {
            for match in template.matches(of: /\{\{\s*(?:secret|field)\.([^}\s]+)\s*\}\}/) where !known.contains(String(match.1)) {
                return "`\(template)` refers to a credential that is not in `credentials`"
            }
        }
        if let logo {
            if logo.color.wholeMatch(of: /#[0-9A-Fa-f]{6}/) == nil { return "`logoColor` must look like `#D50C2D`" }
            if logo.viewBox.wholeMatch(of: /[-0-9. ]+/) == nil
                || logo.path.wholeMatch(of: /[MmZzLlHhVvCcSsQqTtAaEe0-9.,+\s-]+/) == nil {
                return "the logo is not plain SVG path data"
            }
        }
        return nil
    }
}

extension ProviderRegistryDocument.ProviderBlock {
    /// Short name, as in `provider "hcloud"` and `hcloud_server`.
    var name: String { source.split(separator: "/").last.map(String.init) ?? source }
}
