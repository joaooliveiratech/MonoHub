import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
@Observable
final class ShortcutRecordingSession {
    static let shared = ShortcutRecordingSession()

    private(set) var activeAction: WindowAction?
    private(set) var notice: String?

    @ObservationIgnored private var monitor: Any?

    private init() {}

    func toggle(_ action: WindowAction) {
        if activeAction == action {
            cancel()
        } else {
            begin(action)
        }
    }

    func cancel() {
        guard activeAction != nil else { return }
        activeAction = nil
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        HotkeyManager.shared.resume()
    }

    func clearNotice() {
        notice = nil
    }

    func assign(_ shortcut: ShortcutKey?, to action: WindowAction) {
        let partners = TilePreferencesManager.shared.setShortcut(shortcut, for: action)
        if let shortcut, !partners.isEmpty {
            let group = TilePreferencesManager.shared.actions(using: shortcut)
            let names = group.map(\.displayName).joined(separator: " ↔ ")
            notice = localized("%@ cycles between: %@.", shortcut.displayString, names)
        } else {
            notice = nil
        }
    }

    private func begin(_ action: WindowAction) {
        cancel()
        notice = nil
        activeAction = action
        HotkeyManager.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.activeAction != nil else { return event }
            self.handle(event)
            return nil
        }
    }

    private func handle(_ event: NSEvent) {
        guard let action = activeAction else { return }
        let modifiers = ShortcutModifiers(nsEventModifiers: event.modifierFlags)
        let keyCode = Int(event.keyCode)

        if modifiers.isEmpty && keyCode == kVK_Escape {
            cancel()
            return
        }
        if modifiers.isEmpty && (keyCode == kVK_Delete || keyCode == kVK_ForwardDelete) {
            cancel()
            assign(nil, to: action)
            return
        }

        let shortcut = ShortcutKey(keyCode: event.keyCode, modifiers: modifiers)
        guard shortcut.isValidGlobalShortcut else {
            notice = localized("Shortcuts require ⌘, ⌥, or ⌃.")
            NSSound.beep()
            return
        }
        cancel()
        assign(shortcut, to: action)
    }
}

struct ShortcutRecorderView: View {
    let action: WindowAction
    let shortcut: ShortcutKey?
    var isShared: Bool = false

    private var session: ShortcutRecordingSession { .shared }
    private var isRecording: Bool { session.activeAction == action }

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 5) {
            if isShared && !isRecording && shortcut != nil {
                Image(systemName: "arrow.trianglehead.2.clockwise")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.indigo)
            }

            Text(label)
                .font(.callout.monospaced().weight(isRecording ? .semibold : (isShared ? .medium : .regular)))
                .foregroundStyle(isRecording || shortcut == nil ? .secondary : (isShared ? .primary : .primary))
                .lineLimit(1)
                .frame(maxWidth: .infinity)

            if shortcut != nil && !isRecording && isHovered {
                Button {
                    session.assign(nil, to: action)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(localized("Clear Shortcut"))
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 152, height: 27)
        .background(backgroundStyle, in: Capsule(style: .continuous))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(borderColor, lineWidth: isRecording ? 1.5 : (isShared ? 1.0 : 0.75))
        }
        .animation(.snappy(duration: 0.14, extraBounce: 0), value: isRecording)
        .animation(.snappy(duration: 0.14, extraBounce: 0), value: isShared)
        .contentShape(Capsule())
        .onTapGesture {
            session.toggle(action)
        }
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(localized("Shortcut for %@", action.displayName))
        .accessibilityValue(shortcut?.displayString ?? localized("None"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            session.toggle(action)
        }
        .help(isRecording ? localized("Press key combination. Press Esc to cancel or Delete to clear.") : localized("Click to record a new shortcut"))
    }

    private var backgroundStyle: AnyShapeStyle {
        if isRecording {
            return AnyShapeStyle(Color.accentColor.opacity(0.18))
        }
        if isShared && shortcut != nil {
            return AnyShapeStyle(Color.indigo.opacity(isHovered ? 0.16 : 0.10))
        }
        return AnyShapeStyle(Color.primary.opacity(isHovered ? 0.08 : 0.045))
    }

    private var borderColor: Color {
        if isRecording {
            return Color.accentColor
        }
        if isShared && shortcut != nil {
            return Color.indigo.opacity(isHovered ? 0.55 : 0.34)
        }
        return Color.primary.opacity(isHovered ? 0.18 : 0.10)
    }

    private var label: String {
        if isRecording { return localized("Press Keys") }
        return shortcut?.displayString ?? localized("Record Shortcut")
    }
}
