import SwiftUI
import UniformTypeIdentifiers

struct NotchQuickDropView: View {
    private let manager = QuickDropManager.shared

    var body: some View {
        HStack(spacing: 8) {
            ForEach(QuickDropZone.allCases) { zone in
                QuickDropZoneTile(zone: zone)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct QuickDropZoneTile: View {
    let zone: QuickDropZone
    private let manager = QuickDropManager.shared
    @State private var isTargeted = false

    var body: some View {
        let highlighted = isTargeted || manager.hoveredZone == zone

        VStack(spacing: 4) {
            Image(systemName: zone.iconName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(highlighted ? .white : zone.tint)
                .symbolEffect(.bounce, value: highlighted)

            Text(zone.title)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(highlighted ? .white : .white.opacity(0.84))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(highlighted ? zone.tint.opacity(0.45) : Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            highlighted ? zone.tint.opacity(0.95) : Color.white.opacity(0.14),
                            style: StrokeStyle(lineWidth: highlighted ? 1.5 : 0.9, dash: highlighted ? [] : [4, 3])
                        )
                )
        )
        .scaleEffect(highlighted ? 1.04 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.78), value: highlighted)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            manager.performDrop(providers: providers, zone: zone)
        }
        .onChange(of: isTargeted) { _, targeted in
            manager.setTargetActive(targeted, zone: zone)
        }
    }
}
