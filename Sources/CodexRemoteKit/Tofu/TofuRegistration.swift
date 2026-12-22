/// The built-in clouds that run through OpenTofu.
public enum TofuRegistration {
    public static let modules: [TofuModule] = ProviderRegistry.bundled.providers.compactMap(TofuModule.init(entry:))

    public static func module(for kind: ProviderKind) -> TofuModule? {
        modules.first { $0.kind == kind }
    }
}
