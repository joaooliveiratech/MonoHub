import AppKit
import SwiftUI

struct TilingSnapSection: View {
    @Bindable private var prefs = TilePreferencesManager.shared
    @State private var isSystemTilingEnabled = SystemTiling.isEdgeDragTilingEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HubToggleRow(
                title: localized("Snap by dragging to screen edges"),
                subtitle: localized("Drop a window at a screen edge or corner to arrange it."),
                isOn: $prefs.isSnapEnabled
            )

            if prefs.isSnapEnabled {
                Divider()

                if isSystemTilingEnabled {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(localized("macOS native tiling is active"))
                                .font(.system(size: 12, weight: .medium))
                            Text(localized("Disable “Drag windows to screen edges” in Desktop & Dock to avoid conflicts."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(localized("Open System Settings")) {
                            SystemTiling.openDesktopAndDockSettings()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.orange.opacity(0.08))
                    )
                }

                HubToggleRow(
                    title: localized("Show snap area preview"),
                    isOn: $prefs.isSnapPreviewEnabled
                )
                HubToggleRow(
                    title: localized("Haptic feedback on trackpad"),
                    isOn: $prefs.isSnapHapticEnabled
                )

                HubSliderRow(
                    title: localized("Edge sensitivity"),
                    value: Binding(
                        get: { Double(prefs.snapThreshold) },
                        set: { prefs.snapThreshold = CGFloat($0) }
                    ),
                    range: Double(TilePreferencesManager.snapThresholdRange.lowerBound)...Double(TilePreferencesManager.snapThresholdRange.upperBound),
                    step: 5,
                    format: { "\(Int($0)) pt" }
                )

                HStack {
                    Text(localized("Bottom edge"))
                        .font(.system(size: 12.5))
                    Spacer()
                    Picker("", selection: $prefs.bottomEdgeBehavior) {
                        ForEach(BottomEdgeBehavior.allCases, id: \.self) { behavior in
                            Text(behavior.title).tag(behavior)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }

                SnapAreaDiagram(options: prefs.tileOptions, bottomEdge: prefs.bottomEdgeBehavior)
                    .padding(.vertical, 4)
            }

            Divider()

            HubToggleRow(
                title: localized("Restore size when dragging"),
                subtitle: localized("A tiled window returns to its original size when you drag it."),
                isOn: $prefs.restoresSizeOnDrag
            )

            Text(localized("Mouse events are only tracked during a drag, and only with one of these options enabled."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isSystemTilingEnabled = SystemTiling.isEdgeDragTilingEnabled
        }
    }
}

struct TilingModifierDragSection: View {
    @Bindable private var prefs = TilePreferencesManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HubToggleRow(
                title: localized("Move and resize with modifier keys"),
                subtitle: localized("Hold %@ and drag anywhere on the window with the left button to move or right button to resize.", prefs.dragModifier.title),
                isOn: $prefs.isModifierDragEnabled
            )

            if prefs.isModifierDragEnabled {
                Divider()
                HStack {
                    Text(localized("Keys"))
                        .font(.system(size: 12.5))
                    Spacer()
                    Picker("", selection: $prefs.dragModifier) {
                        ForEach(DragModifier.allCases, id: \.self) { modifier in
                            Text(modifier.title).tag(modifier)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }
            }
        }
    }
}

struct TilingSpacingSection: View {
    @Bindable private var prefs = TilePreferencesManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HubSliderRow(
                title: localized("Screen edge margin"),
                value: Binding(
                    get: { Double(prefs.outerMargin) },
                    set: { prefs.outerMargin = CGFloat($0) }
                ),
                range: Double(TilePreferencesManager.marginRange.lowerBound)...Double(TilePreferencesManager.marginRange.upperBound),
                step: 2,
                format: { "\(Int($0)) pt" }
            )
            Divider()
            HubSliderRow(
                title: localized("Gap between windows"),
                value: Binding(
                    get: { Double(prefs.windowGap) },
                    set: { prefs.windowGap = CGFloat($0) }
                ),
                range: Double(TilePreferencesManager.gapRange.lowerBound)...Double(TilePreferencesManager.gapRange.upperBound),
                step: 2,
                format: { "\(Int($0)) pt" }
            )
            Divider()
            HubToggleRow(
                title: localized("Keep margin when maximizing"),
                isOn: $prefs.marginOnMaximize
            )
        }
    }
}

struct TilingRepeatSection: View {
    @Bindable private var prefs = TilePreferencesManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HubToggleRow(
                title: localized("Move to adjacent display when repeating at edge"),
                subtitle: localized("Pressing Left/Right Half or Move again (e.g. ⌥⇧H / ⌥⇧L) moves the window to the next monitor in that direction."),
                isOn: $prefs.moveToAdjacentDisplayOnEdge
            )
            Divider()
            HStack {
                Text(localized("When repeating a half shortcut"))
                    .font(.system(size: 12.5))
                Spacer()
                Picker("", selection: $prefs.repeatBehavior) {
                    ForEach(RepeatBehavior.allCases, id: \.self) { behavior in
                        Text(behavior.title).tag(behavior)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
            }
            Divider()
            HubSliderRow(
                title: localized("Move and resize step"),
                value: Binding(
                    get: { Double(prefs.actionStep) },
                    set: { prefs.actionStep = CGFloat($0) }
                ),
                range: Double(TilePreferencesManager.stepRange.lowerBound)...Double(TilePreferencesManager.stepRange.upperBound),
                step: 10,
                format: { "\(Int($0)) pt" }
            )
            Divider()
            HubSliderRow(
                title: localized("Almost maximize"),
                value: Binding(
                    get: { Double(prefs.almostMaximizePercent) },
                    set: { prefs.almostMaximizePercent = CGFloat($0) }
                ),
                range: Double(TilePreferencesManager.almostMaximizeRange.lowerBound)...Double(TilePreferencesManager.almostMaximizeRange.upperBound),
                step: 5,
                format: { "\(Int($0))%" }
            )
        }
    }
}
