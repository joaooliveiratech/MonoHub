import SwiftUI

struct QuotaUsageBar: View {
    let title: String
    let percent: Double
    let detail: String?
    let pacing: WindowPacing?
    let accentColor: Color
    var isCompact = false
    let subtitle: String?
    var warningThreshold: Double = 70.0
    var criticalThreshold: Double = 90.0
    var isPinnedWindow: Bool = false
    var onTogglePin: (() -> Void)?

    @State private var isHovered = false

    init(
        title: String,
        percent: Double,
        detail: String? = nil,
        pacing: WindowPacing? = nil,
        accentColor: Color = .accentColor,
        isCompact: Bool = false,
        subtitle: String? = nil,
        warningThreshold: Double = 70.0,
        criticalThreshold: Double = 90.0,
        isPinnedWindow: Bool = false,
        onTogglePin: (() -> Void)? = nil
    ) {
        self.title = title
        self.percent = min(max(percent, 0), 100)
        self.detail = detail
        self.pacing = pacing
        self.accentColor = accentColor
        self.isCompact = isCompact
        self.subtitle = subtitle
        self.warningThreshold = warningThreshold
        self.criticalThreshold = criticalThreshold
        self.isPinnedWindow = isPinnedWindow
        self.onTogglePin = onTogglePin
    }

    private var barTint: Color {
        if percent >= criticalThreshold { return .red }
        if percent >= warningThreshold { return .orange }
        return accentColor
    }

    private var valueTint: Color {
        if percent >= criticalThreshold { return .red }
        if percent >= warningThreshold { return .orange }
        return .primary
    }

    private var isFastBurn: Bool {
        pacing?.pace == .ahead && pacing?.paceNote?.hasPrefix("Limit in") == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                HStack(spacing: 4) {
                    if let onTogglePin {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                onTogglePin()
                            }
                        } label: {
                            Image(systemName: isPinnedWindow ? "pin.fill" : "pin")
                                .font(.system(size: isCompact ? 8.5 : 9.5, weight: .medium))
                                .foregroundStyle(isPinnedWindow ? Color.yellow : (isHovered ? Color.primary : Color.secondary.opacity(0.55)))
                                .frame(width: 14, height: 14)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(isPinnedWindow ? localized("Use Automatic Window") : localized("Track This Window in Menu Bar"))
                        .accessibilityLabel(isPinnedWindow ? localized("Use Automatic Window") : localized("Track This Window in Menu Bar"))
                    } else if isPinnedWindow {
                        Image(systemName: "pin.fill")
                            .font(.system(size: isCompact ? 8 : 9))
                            .foregroundStyle(.yellow)
                    }
                    Text(title)
                        .font(.system(size: isCompact ? 11 : 12, weight: isPinnedWindow ? .medium : .regular))
                        .foregroundStyle(isCompact ? .secondary : .primary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if isCompact, let detail {
                    Text(detail)
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                HStack(spacing: 3) {
                    if isFastBurn {
                        Image(systemName: "flame.fill")
                            .font(.system(size: isCompact ? 9 : 10))
                            .foregroundStyle(percent >= warningThreshold ? .red : .orange)
                    } else if let pacing {
                        Text(pacing.pace.glyph)
                            .font(.system(size: isCompact ? 10 : 11, weight: .bold))
                            .foregroundStyle(pacingGlyphColor(pacing.pace))
                    }

                    Text("\(Int(percent.rounded()))%")
                        .font(.system(size: isCompact ? 11 : 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(valueTint)
                        .contentTransition(.numericText(value: percent))
                        .animation(.snappy(duration: 0.3), value: Int(percent))
                }
                .frame(minWidth: 40, alignment: .trailing)
            }

            UsageBar(ratio: percent / 100, tint: barTint, height: isCompact ? 5 : 7)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: isCompact ? 9.5 : 10.5))
                    .foregroundStyle(.secondary.opacity(0.85))
                    .lineLimit(1)
            }

            if !isCompact, let summary = fullDetailText {
                Text(summary)
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .onHover { hovering in
            guard onTogglePin != nil else { return }
            isHovered = hovering
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(localized("%d percent used", Int(percent.rounded())) + (detail.map { ", \($0)" } ?? ""))
    }

    private var fullDetailText: String? {
        var parts: [String] = []
        if let detail, !detail.isEmpty {
            parts.append(detail)
        }
        if let note = pacing?.paceNote, !note.isEmpty {
            parts.append(note)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func pacingGlyphColor(_ pace: PaceState) -> Color {
        switch pace {
        case .ahead: percent >= warningThreshold ? .red : .orange
        case .onTrack: .green
        case .under: .blue
        }
    }
}
