import SwiftUI

struct BrandIcon: View {
    let provider: ProviderType
    var size: CGFloat = 12.0
    var tinted: Bool = true

    var body: some View {
        Image(nsImage: provider.brandIcon)
            .resizable()
            .renderingMode(.template)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .foregroundStyle(tinted ? AnyShapeStyle(provider.accentColor) : AnyShapeStyle(.foreground))
    }
}

struct BrandTile: View {
    let provider: ProviderType
    var size: CGFloat = 28

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        BrandIcon(provider: provider, size: size * 0.56, tinted: false)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.14), radius: 0.5, y: 0.5)
            .frame(width: size, height: size)
            .background(provider.accentColor.gradient, in: shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.32), .white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
            .accessibilityHidden(true)
    }
}
