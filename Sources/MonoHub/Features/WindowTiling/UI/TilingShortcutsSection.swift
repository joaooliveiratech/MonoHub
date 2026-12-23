import AppKit
import SwiftUI

struct TilingShortcutSections: View {
    let query: String

    private let prefs = TilePreferencesManager.shared
    private let session = ShortcutRecordingSession.shared

    @State private var isConfirmingReset = false
    @State private var expandedCategories: Set<ActionCategory> = [.halves, .sizeAndPosition, .focus]

    var body: some View {
        let categories = filteredCategories()
        let sharedGroups = prefs.sharedShortcutGroups

        VStack(alignment: .leading, spacing: 10) {
            if query.isEmpty {
                HStack(alignment: .center, spacing: 8) {
                    if let notice = session.notice {
                        Label(notice, systemImage: "arrow.trianglehead.2.clockwise")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.indigo)
                            .lineLimit(2)
                    } else {
                        Label(
                            localized("Assign the same shortcut to 2 or more actions to toggle between their states."),
                            systemImage: "arrow.trianglehead.2.clockwise"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button(localized("Restore Defaults…")) {
                        isConfirmingReset = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(prefs.customShortcuts.isEmpty && prefs.disabledShortcuts.isEmpty)
                }
                .confirmationDialog(localized("Restore all window shortcuts?"), isPresented: $isConfirmingReset) {
                    Button(localized("Restore Defaults"), role: .destructive) {
                        session.cancel()
                        session.clearNotice()
                        prefs.resetShortcutsToDefaults()
                    }
                } message: {
                    Text(localized("Custom and removed shortcuts return to their original values."))
                }

                if !sharedGroups.isEmpty {
                    SharedShortcutCycleSummaryCard(groups: sharedGroups)
                }
            }

            if categories.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ForEach(categories, id: \.category) { entry in
                    let isOpen = !query.isEmpty || expandedCategories.contains(entry.category)
                    let sharedInCategory = entry.actions.filter { !prefs.sharedPartners(for: $0).isEmpty }.count

                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            guard query.isEmpty else { return }
                            withAnimation(.snappy(duration: 0.2, extraBounce: 0)) {
                                if expandedCategories.contains(entry.category) {
                                    expandedCategories.remove(entry.category)
                                } else {
                                    expandedCategories.insert(entry.category)
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if query.isEmpty {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(.secondary)
                                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                                        .frame(width: 14)
                                }
                                Image(systemName: entry.category.sfSymbol)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 16)
                                Text(entry.category.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if sharedInCategory > 0 {
                                    HStack(spacing: 3) {
                                        Image(systemName: "arrow.trianglehead.2.clockwise")
                                            .font(.system(size: 9, weight: .bold))
                                        Text("\(sharedInCategory)")
                                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    }
                                    .foregroundStyle(.indigo)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.indigo.opacity(0.12)))
                                }
                                Text("\(entry.actions.count)")
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if isOpen {
                            Divider()
                                .padding(.horizontal, 12)
                            VStack(spacing: 6) {
                                ForEach(entry.actions) { action in
                                    ShortcutRow(
                                        action: action,
                                        shortcut: prefs.shortcut(for: action),
                                        partners: prefs.sharedPartners(for: action)
                                    )
                                }
                            }
                            .padding(12)
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.025))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                            )
                    )
                }
            }
        }
    }

    private func filteredCategories() -> [(category: ActionCategory, actions: [WindowAction])] {
        let normalized = query.lowercased()
        return ActionCategory.allCases.compactMap { category in
            let actions = normalized.isEmpty ? category.actions : category.actions.filter { matches($0, category: category, query: normalized) }
            return actions.isEmpty ? nil : (category, actions)
        }
    }

    private func matches(_ action: WindowAction, category: ActionCategory, query: String) -> Bool {
        action.displayName.lowercased().contains(query)
            || action.englishDisplayName.lowercased().contains(query)
            || action.commandName.contains(query)
            || category.title.lowercased().contains(query)
            || (prefs.shortcut(for: action)?.displayString.lowercased().contains(query) ?? false)
    }
}

private struct SharedShortcutCycleSummaryCard: View {
    let groups: [(shortcut: ShortcutKey, actions: [WindowAction])]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.trianglehead.2.clockwise")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.indigo)
                Text(localized("Shared toggle shortcuts"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                StatusBadge("\(groups.count)", color: .indigo)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(groups, id: \.shortcut) { group in
                    HStack(spacing: 8) {
                        Text(group.shortcut.displayString)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.indigo)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.indigo.opacity(0.14))
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(Color.indigo.opacity(0.32), lineWidth: 0.75)
                                    )
                            )

                        HStack(spacing: 4) {
                            ForEach(Array(group.actions.enumerated()), id: \.element.id) { index, action in
                                if index > 0 {
                                    Image(systemName: "arrow.left.arrow.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                HStack(spacing: 4) {
                                    Image(systemName: action.sfSymbol)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                    Text(action.displayName)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.primary.opacity(0.05))
                                )
                            }
                        }

                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.indigo.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.indigo.opacity(0.18), lineWidth: 1)
                )
        )
    }
}

private struct ShortcutRow: View {
    let action: WindowAction
    let shortcut: ShortcutKey?
    let partners: [WindowAction]

    private var session: ShortcutRecordingSession { .shared }
    private var isShared: Bool { !partners.isEmpty }

    var body: some View {
        HStack(spacing: 8) {
            Label(action.displayName, systemImage: action.sfSymbol)
                .font(.system(size: 12.5))
                .lineLimit(1)

            if isShared {
                let partnerNames = partners.map(\.displayName).joined(separator: ", ")
                HStack(spacing: 4) {
                    Image(systemName: "arrow.trianglehead.2.clockwise")
                        .font(.system(size: 9, weight: .bold))
                    Text(localized("Toggles with %@", partnerNames))
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(.indigo)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.indigo.opacity(0.11))
                )
                .help(partnerNames)
            }

            Spacer(minLength: 8)
            ShortcutRecorderView(action: action, shortcut: shortcut, isShared: isShared)
        }
        .padding(.vertical, 1)
        .contextMenu {
            Button(localized("Execute on Active Window")) {
                WindowManager.shared.perform(action: action)
            }
            Divider()
            Button(localized("Restore Default")) {
                session.assign(action.defaultShortcut, to: action)
            }
            .disabled(shortcut == action.defaultShortcut)
            Button(localized("Clear Shortcut")) {
                session.assign(nil, to: action)
            }
            .disabled(shortcut == nil)
        }
    }
}
