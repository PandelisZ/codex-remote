import Foundation

public extension TofuModule {
    /// The runnable module for an `opentofu` entry, or nil for any other type. Its HCL has to
    /// be inline, which it always is once `RemoteProviderRegistry` has fetched it.
    init?(entry: ProviderRegistryDocument.Entry) {
        guard entry.type == ProviderType.openTofu.rawValue, let provider = entry.provider,
              let machine = entry.machineHCL?.inlineText,
              let fallback = entry.fallback?.capabilities else { return nil }
        self.init(
            kind: ProviderKind(entry.id),
            displayName: entry.displayName,
            blurb: entry.blurb,
            providerSource: provider.source,
            providerVersion: provider.version,
            providerBody: provider.body,
            credentialFields: entry.credentialFields,
            tokenHelpURL: entry.tokenHelpURL,
            machineBody: machine,
            catalogBody: entry.catalogHCL?.inlineText,
            parseCatalog: { ProviderCapabilities(catalog: $0, fallback: fallback) },
            fallbackCapabilities: { fallback },
            environment: { fields, secrets in
                let raw = secrets.mapValues(\.raw)
                return entry.environment
                    .mapValues { ProviderRegistryDocument.expand($0, fields: fields, secrets: raw) }
                    // An optional credential left blank must be absent, not an empty string.
                    .filter { !$0.value.isEmpty }
            },
            sshUser: entry.sshUser,
            managesSSHKey: entry.managesSSHKey,
            extraVariables: { request in
                entry.variables.mapValues {
                    ProviderRegistryDocument.expand(
                        $0, fields: [:], secrets: [:],
                        request: ["name": request.name, "region": request.region,
                                  "size": request.size, "image": request.image])
                }
            }
        )
    }
}

extension ProviderRegistryDocument.Entry {
    var credentialFields: [CredentialField] {
        credentials.map {
            CredentialField(key: $0.key, label: $0.label, help: $0.help ?? "",
                            style: $0.secret ? .secret : .plain,
                            environmentVariable: $0.environmentVariable, isOptional: $0.optional)
        }
    }
}

private extension ProviderRegistryDocument.Capabilities {
    var capabilities: ProviderCapabilities {
        ProviderCapabilities(
            regions: regions.map { Region(slug: $0.id, name: $0.label, country: $0.country) },
            sizes: sizes.map {
                InstanceSize(slug: $0.id, name: $0.label, vcpus: $0.vcpus ?? 0, memoryGB: $0.memoryGB ?? 0,
                             diskGB: $0.diskGB ?? 0, monthlyPrice: $0.monthlyPrice,
                             currency: $0.currency ?? "USD", availableRegions: $0.regions ?? [],
                             architecture: $0.architecture ?? "x86")
            },
            images: images.map { OSImage(slug: $0.id, name: $0.label, architecture: $0.architecture) },
            recommendedImage: defaultImage ?? images.first?.id ?? "",
            recommendedSize: defaultSize ?? sizes.first?.id ?? "",
            recommendedRegion: defaultRegion ?? regions.first?.id ?? "")
    }
}

private extension OSImage {
    init(slug: String, name: String, architecture: String?) {
        let isDebian = (slug + name).lowercased().contains("debian")
        self.init(slug: slug, name: name, family: isDebian ? "debian" : "ubuntu",
                  architecture: architecture ?? "x86")
    }
}

extension ProviderCapabilities {
    /// Reads what `catalog.tf` returned. The names are fixed, so there is nothing to map: any
    /// unit conversion is done in the HCL, next to the data it belongs to. A list that is
    /// missing or empty keeps the fallback's.
    init(catalog: [String: Any], fallback: ProviderCapabilities) {
        func rows(_ name: String) -> [[String: Any]] {
            (catalog[name] as? [[String: Any]] ?? []).filter { !($0["id"] as? String ?? "").isEmpty }
        }
        func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
        func text(_ row: [String: Any], _ key: String) -> String? { row[key] as? String }

        let liveRegions = rows("regions").map {
            Region(slug: $0["id"] as! String, name: text($0, "label") ?? $0["id"] as! String,
                   country: text($0, "country"))
        }
        let liveSizes = rows("sizes").map {
            InstanceSize(slug: $0["id"] as! String, name: text($0, "label") ?? $0["id"] as! String,
                         vcpus: Int(number($0["vcpus"]) ?? 0), memoryGB: number($0["memory_gb"]) ?? 0,
                         diskGB: Int(number($0["disk_gb"]) ?? 0), monthlyPrice: number($0["monthly_price"]),
                         currency: text($0, "currency") ?? "USD",
                         availableRegions: $0["regions"] as? [String] ?? [],
                         architecture: text($0, "architecture") ?? "x86")
        }.sorted { ($0.monthlyPrice ?? .infinity) < ($1.monthlyPrice ?? .infinity) }
        let liveImages = rows("images").map {
            OSImage(slug: $0["id"] as! String, name: text($0, "label") ?? $0["id"] as! String,
                    architecture: text($0, "architecture"))
        }

        let regions = liveRegions.isEmpty ? fallback.regions : liveRegions
        let sizes = liveSizes.isEmpty ? fallback.sizes : liveSizes
        let images = liveImages.isEmpty ? fallback.images : liveImages
        self.init(
            regions: regions, sizes: sizes, images: images,
            recommendedImage: images.contains { $0.slug == fallback.recommendedImage }
                ? fallback.recommendedImage
                : Self.newestUbuntu(in: images)?.slug ?? images.first?.slug ?? "",
            recommendedSize: sizes.contains { $0.slug == fallback.recommendedSize }
                ? fallback.recommendedSize
                : sizes.first { $0.vcpus >= 2 && $0.memoryGB >= 4 }?.slug ?? sizes.first?.slug ?? "",
            recommendedRegion: regions.contains { $0.slug == fallback.recommendedRegion }
                ? fallback.recommendedRegion : regions.first?.slug ?? "")
    }
}
