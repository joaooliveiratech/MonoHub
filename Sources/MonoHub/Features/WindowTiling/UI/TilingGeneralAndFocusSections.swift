import AppKit
import SwiftUI

struct TilingGeneralSection: View {
    @Bindable private var prefs = TilePreferencesManager.shared

    private static let quickActions: [WindowAction] = [.leftHalf, .rightHalf, .maximize, .almostMaximize, .center, .restore]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HubToggleRow(
                title: localized("Menu bar icon"),
                isOn: $prefs.showMenuBarIcon
            )

            Divider()

            HStack {
                Text(localized("Test on this window"))
                    .font(.system(size: 12.5))
                Spacer()
                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(Self.quickActions) { action in
                            Button {
                                WindowManager.shared.perform(action: action)
                            } label: {
                                Image(systemName: action.sfSymbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(width: 24, height: 22)
                            }
                            .buttonStyle(.glass)
                            .help(action.displayName)
                        }
                    }
                }
            }
        }
    }
}

struct TilingSmartFocusSection: View {
    @Bindable private var prefs = TilePreferencesManager.shared
    private let windowManager = WindowManager.shared

    private static let focusQuickActions: [WindowAction] = [
        .focusLastWindow,
        .focusQueueNext,
        .swapWithLastWindow
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label(localized("Active focus queue"), systemImage: "rectangle.stack")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)

                    StatusBadge(
                        "\(windowManager.focusQueuePreview.count)",
                        color: .mint
                    )

                    Spacer()

                    Button {
                        windowManager.refreshFocusQueuePreview()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help(localized("Refresh focus queue"))
                }

                if windowManager.focusQueuePreview.isEmpty {
                    Text(localized("Switch between windows to populate the MRU focus queue."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(windowManager.focusQueuePreview.prefix(8).enumerated()), id: \.element.windowID) { index, item in
                                Button {
                                    windowManager.focusWindowFromPreview(item)
                                } label: {
                                    FocusQueuePreviewChip(ref: item, rank: index)
                                }
                                .buttonStyle(.plain)
                                .help(item.displayLabel)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(Self.focusQuickActions) { action in
                            Button {
                                WindowManager.shared.perform(action: action)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: action.sfSymbol)
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(action.displayName)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .lineLimit(1)
                                    if let shortcut = prefs.shortcut(for: action) {
                                        Text(shortcut.displayString)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.03))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
                    )
            )

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(localized("Focus queue scope"))
                        .font(.system(size: 12.5))
                    Text(localized("Choose whether MRU switching and directional focus stay on the active monitor or span all displays."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Picker("", selection: $prefs.focusScope) {
                    ForEach(FocusScope.allCases, id: \.self) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .labelsHidden()
                .frame(width: 210)
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(localized("When no window exists in direction"))
                        .font(.system(size: 12.5))
                    Text(localized("Directional focus also breaks ties between stacked windows using MRU recency."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Picker("", selection: $prefs.directionalFocusFallback) {
                    ForEach(DirectionalFocusFallback.allCases, id: \.self) { fallback in
                        Text(fallback.title).tag(fallback)
                    }
                }
                .labelsHidden()
                .frame(width: 230)
            }

            Divider()

            HubToggleRow(
                title: localized("Show Liquid Glass focus HUD"),
                subtitle: localized("Displays a brief floating queue pill when alternating or stepping through windows."),
                isOn: $prefs.showFocusHUD
            )

            Divider()

            HubToggleRow(
                title: localized("Move cursor to focused window"),
                subtitle: localized("Centers the pointer on the target window after keyboard focus switches."),
                isOn: $prefs.warpCursorOnFocus
            )
        }
        .onAppear {
            windowManager.refreshFocusQueuePreview()
        }
        .onChange(of: prefs.focusScope) { _, _ in
            windowManager.refreshFocusQueuePreview()
        }
    }
}

private struct FocusQueuePreviewChip: View {
    let ref: FocusWindowRef
    let rank: Int

    @State private var isHovered = false

    private var roleBadge: String? {
        switch rank {
        case 0: return localized("Current")
        case 1: return localized("Last")
        default: return "#\(rank + 1)"
        }
    }

    private var badgeTint: Color {
        switch rank {
        case 0: return .accentColor
        case 1: return .mint
        default: return .secondary
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        HStack(spacing: 8) {
            FocusAppIconView(pid: ref.pid, size: 22)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text(ref.appName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let roleBadge {
                        Text(roleBadge)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(badgeTint)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(badgeTint.opacity(0.14)))
                    }
                }

                if !ref.title.isEmpty && ref.title != ref.appName {
                    Text(ref.title)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: 190, alignment: .leading)
        .background(
            shape.fill(
                rank == 0
                    ? Color.accentColor.opacity(0.11)
                    : Color.primary.opacity(isHovered ? 0.08 : 0.04)
            )
        )
        .overlay(
            shape.strokeBorder(
                rank == 0 ? Color.accentColor.opacity(0.42) : Color.primary.opacity(isHovered ? 0.16 : 0.08),
                lineWidth: 0.75
            )
        )
        .onHover { isHovered = $0 }
    }
}
