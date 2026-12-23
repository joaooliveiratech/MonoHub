import AppKit
import Carbon.HIToolbox
import Foundation
import Observation

public enum PushToTalkMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case pushToTalk
    case pushToMute
    case doubleTapToggle

    public var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .off: return localized("Disabled")
        case .pushToTalk: return localized("Push-to-Talk (Hold to Speak)")
        case .pushToMute: return localized("Push-to-Mute (Hold to Mute)")
        case .doubleTapToggle: return localized("Double-Tap to Toggle Mute")
        }
    }

    var shortLabel: String {
        switch self {
        case .off: return localized("Off")
        case .pushToTalk: return "PTT"
        case .pushToMute: return "PTM"
        case .doubleTapToggle: return localized("Toggle")
        }
    }
}

public enum PushToTalkShortcutPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case optionSpace
    case controlSpace
    case optionM
    case commandShiftM
    case f13

    public var id: String { rawValue }

    var displayLabel: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlSpace: return "⌃ Space"
        case .optionM: return "⌥ M"
        case .commandShiftM: return "⌘⇧ M"
        case .f13: return "F13"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .optionSpace, .controlSpace: return UInt32(kVK_Space)
        case .optionM, .commandShiftM: return UInt32(kVK_ANSI_M)
        case .f13: return UInt32(kVK_F13)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .optionSpace, .optionM: return UInt32(optionKey)
        case .controlSpace: return UInt32(controlKey)
        case .commandShiftM: return UInt32(cmdKey | shiftKey)
        case .f13: return 0
        }
    }
}

/// Manages global Push-to-Talk / Push-to-Mute / Double-Tap Toggle shortcuts via Carbon HotKeys
/// (supports both press and release events without requiring Accessibility permission),
/// optional subtle audio confirmation, instant Notch HUD feedback, and persistent Notch indicator.
@Observable
@MainActor
final class PushToTalkManager {
    static let shared = PushToTalkManager()

    nonisolated static let hotKeySignature: OSType = 0x4D485054 // 'MHPT'
    nonisolated static let hotKeyID: UInt32 = 1

    var mode: PushToTalkMode = .off {
        didSet {
            guard !isInitializing else { return }
            persistSettings()
            applyModeTransition(from: oldValue, to: mode)
            syncHotKeyRegistration()
        }
    }

    var shortcutPreset: PushToTalkShortcutPreset = .optionSpace {
        didSet {
            guard !isInitializing else { return }
            persistSettings()
            if isHotKeyRegistered {
                unregisterHotKey()
                syncHotKeyRegistration()
            }
        }
    }

    var playFeedbackSound: Bool = true {
        didSet {
            guard !isInitializing else { return }
            persistSettings()
        }
    }

    var showPersistentNotchIndicator: Bool = true {
        didSet {
            guard !isInitializing else { return }
            persistSettings()
        }
    }

    private(set) var isHotkeyHeld: Bool = false
    private(set) var isFeatureActive: Bool = false
    private(set) var isHotKeyRegistered: Bool = false

    /// True when the persistent Notch indicator should be visible.
    var shouldShowNotchIndicator: Bool {
        guard showPersistentNotchIndicator else { return false }
        return mode != .off
    }

    @ObservationIgnored private var isInitializing = true
    @ObservationIgnored private var hotKeyRef: EventHotKeyRef?
    @ObservationIgnored private var eventHandlerRef: EventHandlerRef?
    @ObservationIgnored private var lastTapTimestamp: Date = .distantPast
    @ObservationIgnored private var previousMuteBeforeHold: Bool = false

    private static let modeKey = "MonoHub_PushToTalk_Mode"
    private static let shortcutKey = "MonoHub_PushToTalk_Shortcut"
    private static let feedbackSoundKey = "MonoHub_PushToTalk_Sound"
    private static let notchIndicatorKey = "MonoHub_PushToTalk_NotchIndicator"
    private static let doubleTapWindow: TimeInterval = 0.35

    private init() {
        let defaults = UserDefaults.standard
        if let rawMode = defaults.string(forKey: Self.modeKey),
           let parsed = PushToTalkMode(rawValue: rawMode) {
            self.mode = parsed
        }
        if let rawShortcut = defaults.string(forKey: Self.shortcutKey),
           let parsed = PushToTalkShortcutPreset(rawValue: rawShortcut) {
            self.shortcutPreset = parsed
        }
        if defaults.object(forKey: Self.feedbackSoundKey) != nil {
            self.playFeedbackSound = defaults.bool(forKey: Self.feedbackSoundKey)
        }
        if defaults.object(forKey: Self.notchIndicatorKey) != nil {
            self.showPersistentNotchIndicator = defaults.bool(forKey: Self.notchIndicatorKey)
        }
        isInitializing = false
    }

    func start() {
        isFeatureActive = true
        syncHotKeyRegistration()
    }

    func stop() {
        isFeatureActive = false
        if isHotkeyHeld {
            handleKeyReleased()
        }
        unregisterHotKey()
    }

    func handleKeyPressed() {
        guard mode != .off else { return }
        let audio = AudioDeviceManager.shared

        switch mode {
        case .off:
            return
        case .pushToTalk:
            guard !isHotkeyHeld else { return }
            isHotkeyHeld = true
            previousMuteBeforeHold = audio.isInputMuted
            audio.setInputMuted(false)
            playTone(unmuted: true)
            showMicHUD(muted: false, title: localized("Push-to-Talk"))
        case .pushToMute:
            guard !isHotkeyHeld else { return }
            isHotkeyHeld = true
            previousMuteBeforeHold = audio.isInputMuted
            audio.setInputMuted(true)
            playTone(unmuted: false)
            showMicHUD(muted: true, title: localized("Push-to-Mute"))
        case .doubleTapToggle:
            let now = Date()
            if now.timeIntervalSince(lastTapTimestamp) <= Self.doubleTapWindow {
                lastTapTimestamp = .distantPast
                audio.toggleInputMute()
                let isNowMuted = audio.isInputMuted
                playTone(unmuted: !isNowMuted)
                showMicHUD(muted: isNowMuted, title: audio.currentInputDevice?.name)
            } else {
                lastTapTimestamp = now
            }
        }
    }

    func handleKeyReleased() {
        guard isHotkeyHeld else { return }
        isHotkeyHeld = false
        let audio = AudioDeviceManager.shared

        switch mode {
        case .pushToTalk:
            audio.setInputMuted(true)
            playTone(unmuted: false)
            showMicHUD(muted: true, title: localized("Push-to-Talk"))
        case .pushToMute:
            audio.setInputMuted(previousMuteBeforeHold)
            playTone(unmuted: !previousMuteBeforeHold)
            showMicHUD(muted: previousMuteBeforeHold, title: localized("Push-to-Mute"))
        case .off, .doubleTapToggle:
            break
        }
    }

    private func applyModeTransition(from oldMode: PushToTalkMode, to newMode: PushToTalkMode) {
        if isHotkeyHeld {
            isHotkeyHeld = false
        }
        guard oldMode != newMode else { return }
        // In Push-to-Talk mode, default mic state is muted until the user holds the key
        if newMode == .pushToTalk {
            AudioDeviceManager.shared.setInputMuted(true)
        } else if oldMode == .pushToTalk && newMode == .off {
            AudioDeviceManager.shared.setInputMuted(false)
        }
    }

    private func showMicHUD(muted: Bool, title: String?) {
        guard !AppInfo.isRunningTests else { return }
        HUDManager.shared.showHUD(
            type: .micMute,
            value: muted ? 0.0 : AudioDeviceManager.shared.inputVolume,
            isMuted: muted,
            displayTitle: title
        )
    }

    private func playTone(unmuted: Bool) {
        guard playFeedbackSound, !AppInfo.isRunningTests else { return }
        let soundName = NSSound.Name(unmuted ? "Tink" : "Pop")
        if let sound = NSSound(named: soundName) {
            sound.volume = 0.22
            sound.play()
        }
    }

    private func syncHotKeyRegistration() {
        guard !AppInfo.isRunningTests else { return }
        if isFeatureActive && mode != .off {
            registerHotKey()
        } else {
            unregisterHotKey()
        }
    }

    private func registerHotKey() {
        guard hotKeyRef == nil else { return }

        if eventHandlerRef == nil {
            var eventTypes = [
                EventTypeSpec(
                    eventClass: OSType(kEventClassKeyboard),
                    eventKind: OSType(kEventHotKeyPressed)
                ),
                EventTypeSpec(
                    eventClass: OSType(kEventClassKeyboard),
                    eventKind: OSType(kEventHotKeyReleased)
                )
            ]

            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                pushToTalkHotKeyHandler,
                eventTypes.count,
                &eventTypes,
                Unmanaged.passUnretained(self).toOpaque(),
                &eventHandlerRef
            )
            guard status == noErr else { return }
        }

        let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyID)
        let status = RegisterEventHotKey(
            shortcutPreset.keyCode,
            shortcutPreset.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr {
            isHotKeyRegistered = true
        } else {
            hotKeyRef = nil
            isHotKeyRegistered = false
        }
    }

    private func unregisterHotKey() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let ref = eventHandlerRef {
            RemoveEventHandler(ref)
            eventHandlerRef = nil
        }
        isHotKeyRegistered = false
    }

    private func persistSettings() {
        guard !AppInfo.isRunningTests else { return }
        let defaults = UserDefaults.standard
        defaults.set(mode.rawValue, forKey: Self.modeKey)
        defaults.set(shortcutPreset.rawValue, forKey: Self.shortcutKey)
        defaults.set(playFeedbackSound, forKey: Self.feedbackSoundKey)
        defaults.set(showPersistentNotchIndicator, forKey: Self.notchIndicatorKey)
    }

#if DEBUG
    func resetForTests() {
        isHotkeyHeld = false
        lastTapTimestamp = .distantPast
        mode = .off
        shortcutPreset = .optionSpace
        playFeedbackSound = true
        showPersistentNotchIndicator = true
    }
#endif
}

nonisolated private func pushToTalkHotKeyHandler(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else {
        return OSStatus(eventNotHandledErr)
    }

    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamType(typeEventHotKeyID),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )

    guard status == noErr,
          hotKeyID.signature == PushToTalkManager.hotKeySignature,
          hotKeyID.id == PushToTalkManager.hotKeyID else {
        return OSStatus(eventNotHandledErr)
    }

    let kind = GetEventKind(event)
    let manager = Unmanaged<PushToTalkManager>.fromOpaque(userData).takeUnretainedValue()
    Task { @MainActor in
        guard manager.isFeatureActive else { return }
        if kind == OSType(kEventHotKeyPressed) {
            manager.handleKeyPressed()
        } else if kind == OSType(kEventHotKeyReleased) {
            manager.handleKeyReleased()
        }
    }

    return noErr
}
