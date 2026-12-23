import AppKit
import Foundation
import Observation

@MainActor
enum TilingFeature: FeatureModule {
    private(set) static var isActive = false
    private(set) static var isSuspendedForPower = false
    private static var isObservingPreferences = false
    private static var workspacePowerObservers: [any NSObjectProtocol] = []
    private static var distributedPowerObservers: [any NSObjectProtocol] = []

    static func activate() {
        guard !isActive else { return }
        isActive = true
        isSuspendedForPower = false

        WindowManager.shared.startObserving()
        TileAccessibilityManager.shared.startObserving()
        HotkeyManager.shared.start()
        startPowerObservers()
        applyPreferences()
        observePreferences()
    }

    static func deactivate() {
        guard isActive else { return }
        isActive = false
        isSuspendedForPower = false

        stopPowerObservers()
        ShortcutRecordingSession.shared.cancel()
        HotkeyManager.shared.stop()
        SnapManager.shared.stop()
        ModifierDragManager.shared.stop()
        SnapPreviewPanel.release()
        FocusQueuePanel.release()
        TileStatusItemController.shared.setVisible(false)
        TileAccessibilityManager.shared.stopObserving()
        WindowManager.shared.stopObserving()
    }

    static func suspendForSleepOrLock() {
        guard isActive, !isSuspendedForPower else { return }
        isSuspendedForPower = true
        ShortcutRecordingSession.shared.cancel()
        HotkeyManager.shared.suspend()
        SnapManager.shared.stop()
        ModifierDragManager.shared.stop()
        SnapPreviewPanel.release()
        FocusQueuePanel.release()
    }

    static func resumeFromSleepOrLock() {
        guard isActive, isSuspendedForPower else { return }
        isSuspendedForPower = false
        HotkeyManager.shared.resume()
        applyPreferences()
    }

    private static func startPowerObservers() {
        guard workspacePowerObservers.isEmpty && distributedPowerObservers.isEmpty else { return }
        let suspend: @Sendable (Notification) -> Void = { _ in
            Task { @MainActor in
                TilingFeature.suspendForSleepOrLock()
            }
        }
        let resume: @Sendable (Notification) -> Void = { _ in
            Task { @MainActor in
                TilingFeature.resumeFromSleepOrLock()
            }
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        workspacePowerObservers = [
            wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main, using: suspend),
            wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main, using: suspend),
            wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: resume),
            wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: resume)
        ]

        let distCenter = DistributedNotificationCenter.default()
        distributedPowerObservers = [
            distCenter.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main, using: suspend),
            distCenter.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main, using: resume)
        ]
    }

    private static func stopPowerObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        workspacePowerObservers.forEach { wsCenter.removeObserver($0) }
        workspacePowerObservers.removeAll()

        let distCenter = DistributedNotificationCenter.default()
        distributedPowerObservers.forEach { distCenter.removeObserver($0) }
        distributedPowerObservers.removeAll()
    }

    private static func applyPreferences() {
        guard !isSuspendedForPower else { return }
        WindowManager.shared.refreshFocusObserverIfNeeded()
        HotkeyManager.shared.reload()
        SnapManager.shared.reload()
        ModifierDragManager.shared.reload()
        let controller = TileStatusItemController.shared
        controller.setVisible(TilePreferencesManager.shared.showMenuBarIcon)
        controller.rebuildMenu()
    }

    private static func observePreferences() {
        guard !isObservingPreferences else { return }
        isObservingPreferences = true
        withObservationTracking {
            let prefs = TilePreferencesManager.shared
            _ = prefs.customShortcuts
            _ = prefs.disabledShortcuts
            _ = prefs.isMouseTrackingNeeded
            _ = prefs.isModifierDragEnabled
            _ = prefs.showMenuBarIcon
            _ = TileAccessibilityManager.shared.isTrusted
        } onChange: {
            Task { @MainActor in
                isObservingPreferences = false
                guard isActive else { return }
                applyPreferences()
                observePreferences()
            }
        }
    }
}
