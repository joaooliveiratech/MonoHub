import AppKit
import SwiftUI

enum TilingSettingsSectionID: String, CaseIterable, Identifiable {
    case general
    case smartFocus
    case snap
    case modifierDrag
    case spacing
    case fineTuning
    case shortcuts
    case exclusions
    case backup

    var id: String { rawValue }
}

struct WindowTilingView: View {
    @Bindable private var prefs = TilePreferencesManager.shared
    private let accessibility = TileAccessibilityManager.shared
    private let session = ShortcutRecordingSession.shared

    @State private var searchText = ""
    @State private var expandedSections: Set<TilingSettingsSectionID> = []

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespaces)
    }

    private var shortcutsBadgeText: String {
        let shared = prefs.sharedShortcutCount
        if shared > 0 {
            return "\(prefs.activeShortcutCount) • \(shared) ⇄"
        }
        return "\(prefs.activeShortcutCount)"
    }

    var body: some View {
        VStack(spacing: 0) {
            HubModuleHeader(
                title: localized("Window Tiling"),
                subtitle: localized("Magnetic edge-drag snapping, smart MRU focus queue, and global window shortcuts."),
                systemImage: "rectangle.split.2x2",
                tint: .indigo
            ) {
                StatusBadge(
                    accessibility.isTrusted ? localized("Granted") : localized("Required"),
                    icon: accessibility.isTrusted ? "checkmark.shield.fill" : "lock.shield.fill",
                    color: accessibility.isTrusted ? .green : .orange
                )
            }

            ScrollView {
                VStack(spacing: 10) {
                    if trimmedQuery.isEmpty {
                        TilingPermissionsCard()

                        TilingQuickStatusStrip(expandedSections: $expandedSections)

                        HubAccordionSection(
                            title: localized("General"),
                            subtitle: localized("Test on this window"),
                            badgeText: prefs.showMenuBarIcon ? localized("Menu bar icon") : localized("Automatic"),
                            badgeColor: .indigo,
                            systemImage: "rectangle.split.2x2.fill",
                            tint: .indigo,
                            isExpanded: $expandedSections.contains(.general)
                        ) {
                            TilingGeneralSection()
                        }

                        HubAccordionSection(
                            title: localized("Smart focus & queue"),
                            subtitle: localized("Switch to the last window, step through the MRU queue, and navigate spatially."),
                            badgeText: prefs.focusScope.title,
                            badgeColor: .mint,
                            systemImage: "rectangle.stack.badge.play",
                            tint: .mint,
                            isExpanded: $expandedSections.contains(.smartFocus)
                        ) {
                            TilingSmartFocusSection()
                        }

                        HubAccordionSection(
                            title: localized("Snap to edges"),
                            subtitle: localized("Drop a window at a screen edge or corner to arrange it."),
                            badgeText: prefs.isSnapEnabled ? "\(Int(prefs.snapThreshold)) pt" : localized("Disabled"),
                            badgeColor: prefs.isSnapEnabled ? .blue : .secondary,
                            systemImage: "rectangle.inset.topleft.filled",
                            tint: .blue,
                            isExpanded: $expandedSections.contains(.snap)
                        ) {
                            TilingSnapSection()
                        }

                        HubAccordionSection(
                            title: localized("Modifier drag"),
                            subtitle: localized("Move and resize with modifier keys"),
                            badgeText: prefs.isModifierDragEnabled ? prefs.dragModifier.title : localized("Disabled"),
                            badgeColor: prefs.isModifierDragEnabled ? .teal : .secondary,
                            systemImage: "arrow.up.and.down.and.arrow.left.and.right",
                            tint: .teal,
                            isExpanded: $expandedSections.contains(.modifierDrag)
                        ) {
                            TilingModifierDragSection()
                        }

                        HubAccordionSection(
                            title: localized("Spacing"),
                            subtitle: "\(localized("Screen edge margin")) • \(localized("Gap between windows"))",
                            badgeText: "\(Int(prefs.outerMargin)) pt / \(Int(prefs.windowGap)) pt",
                            badgeColor: .purple,
                            systemImage: "square.resize",
                            tint: .purple,
                            isExpanded: $expandedSections.contains(.spacing)
                        ) {
                            TilingSpacingSection()
                        }

                        HubAccordionSection(
                            title: localized("Fine tuning"),
                            subtitle: localized("When repeating a half shortcut"),
                            badgeText: prefs.repeatBehavior.title,
                            badgeColor: .cyan,
                            systemImage: "slider.horizontal.3",
                            tint: .cyan,
                            isExpanded: $expandedSections.contains(.fineTuning)
                        ) {
                            TilingRepeatSection()
                        }

                        HubAccordionSection(
                            title: localized("Keyboard shortcuts"),
                            subtitle: localized("Click a shortcut and press the new combination. Esc cancels, Delete clears."),
                            badgeText: shortcutsBadgeText,
                            badgeColor: prefs.sharedShortcutCount > 0 ? .indigo : .pink,
                            systemImage: "keyboard.fill",
                            tint: .pink,
                            isExpanded: $expandedSections.contains(.shortcuts)
                        ) {
                            TilingShortcutSections(query: "")
                        }

                        HubAccordionSection(
                            title: localized("Ignored apps"),
                            subtitle: localized("Shortcuts, snapping, and modifier drag do not affect windows of these apps."),
                            badgeText: localized("%d excluded", prefs.excludedBundleIdentifiers.count),
                            badgeColor: .orange,
                            systemImage: "eye.slash.fill",
                            tint: .orange,
                            isExpanded: $expandedSections.contains(.exclusions)
                        ) {
                            TilingExcludedAppsSection()
                        }

                        HubAccordionSection(
                            title: localized("Backup"),
                            subtitle: localized("Saves shortcuts, margins, snapping, and ignored apps to a local JSON file."),
                            badgeText: "JSON",
                            badgeColor: .green,
                            systemImage: "externaldrive.fill.badge.checkmark",
                            tint: .green,
                            isExpanded: $expandedSections.contains(.backup)
                        ) {
                            TilingBackupSection()
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            TilingShortcutSections(query: trimmedQuery)
                        }
                        .hubCard(cornerRadius: 12, padding: 16)
                    }
                }
                .padding(20)
            }
        }
        .searchable(text: $searchText, placement: .toolbar, prompt: localized("Search shortcuts"))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                AccordionExpandToolbarButton(expandedSections: $expandedSections)
            }
        }
        .task(id: accessibility.isTrusted) {
            await accessibility.monitorUntilTrusted()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibility.refresh()
            if expandedSections.contains(.smartFocus) {
                WindowManager.shared.refreshFocusQueuePreview()
            }
        }
        .onDisappear {
            session.cancel()
            session.clearNotice()
        }
    }
}

private struct TilingQuickStatusStrip: View {
    @Binding var expandedSections: Set<TilingSettingsSectionID>

    private let prefs = TilePreferencesManager.shared

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                statusPill(
                    title: localized("Keyboard shortcuts"),
                    value: "\(prefs.activeShortcutCount)",
                    icon: "keyboard.fill",
                    tint: .pink,
                    section: .shortcuts
                )

                if prefs.sharedShortcutCount > 0 {
                    statusPill(
                        title: localized("Shared toggle shortcuts"),
                        value: "\(prefs.sharedShortcutCount)",
                        icon: "arrow.trianglehead.2.clockwise",
                        tint: .indigo,
                        section: .shortcuts
                    )
                }

                statusPill(
                    title: localized("Snap to edges"),
                    value: prefs.isSnapEnabled ? "\(Int(prefs.snapThreshold)) pt" : localized("Disabled"),
                    icon: "rectangle.inset.topleft.filled",
                    tint: prefs.isSnapEnabled ? .blue : .secondary,
                    section: .snap
                )

                statusPill(
                    title: localized("Modifier drag"),
                    value: prefs.isModifierDragEnabled ? prefs.dragModifier.title : localized("Disabled"),
                    icon: "arrow.up.and.down.and.arrow.left.and.right",
                    tint: prefs.isModifierDragEnabled ? .teal : .secondary,
                    section: .modifierDrag
                )

                Spacer(minLength: 0)
            }
        }
    }

    private func statusPill(
        title: String,
        value: String,
        icon: String,
        tint: Color,
        section: TilingSettingsSectionID
    ) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.22, extraBounce: 0)) {
                if expandedSections.contains(section) {
                    expandedSections.remove(section)
                } else {
                    expandedSections.insert(section)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(value)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
        }
        .buttonStyle(.glass)
        .controlSize(.small)
    }
}

private struct TilingPermissionsCard: View {
    private let accessibility = TileAccessibilityManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WindowPermissionRow(
                title: localized("Accessibility"),
                detail: localized("Required to move and resize windows of other apps."),
                systemImage: "accessibility",
                tint: .blue,
                isGranted: accessibility.isTrusted,
                missingLabel: localized("Required")
            ) {
                accessibility.promptIfNeeded()
                accessibility.openSystemSettings()
            }

            if !accessibility.isTrusted {
                Text(localized("Shortcuts remain registered, but only act on windows after access is granted."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.background.secondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            accessibility.isTrusted ? Color.primary.opacity(0.08) : Color.orange.opacity(0.35),
                            lineWidth: 1
                        )
                )
        )
    }
}
