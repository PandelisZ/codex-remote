import SwiftUI
import AppKit
import CodexRemoteKit

/// A cloud's own mark, so it is recognised before it is read. A cloud that ships no logo gets a
/// plain symbol.
///
/// The marks come with each provider (`providers/<id>/logo.svg`). They remain their owners'
/// trademarks and only say which service an account belongs to.
struct ProviderLogo: View {
    let kind: ProviderKind
    var size: CGFloat = 28

    var body: some View {
        let logo = ProviderRegistry.shared.descriptor(for: kind)?.logo
        let shape = RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
        shape
            .fill(logo.map { Color(hex: $0.color) } ?? Color(nsColor: .systemGray))
            .overlay {
                if let image = logo.flatMap(Self.image) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.2)
                } else {
                    Image(systemName: kind == .existingHost ? "desktopcomputer" : "cloud.fill")
                        .font(.system(size: size * 0.46, weight: .medium))
                }
            }
            .foregroundStyle(.white)
            // Dark marks would otherwise sink into a dark window.
            .overlay { shape.strokeBorder(.white.opacity(0.14)) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private static let cache = NSCache<NSString, NSImage>()

    private static func image(for logo: ProviderRegistryDocument.Logo) -> NSImage? {
        if let known = cache.object(forKey: logo.path as NSString) { return known }
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"\(logo.viewBox)\"><path d=\"\(logo.path)\"/></svg>"
        guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
        image.isTemplate = true
        cache.setObject(image, forKey: logo.path as NSString)
        return image
    }
}

private extension Color {
    /// `#RRGGBB`, which the registry has already checked.
    init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}
