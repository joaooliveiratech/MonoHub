import AppKit
import Foundation
import Observation

@MainActor
enum SwitcherFeature: FeatureModule {
    private(set) static var isActive = false
    private static var isObservingPreferences = false
    private static var accessibilityObservers: [any NSObjectProtocol] = []
    private static var powerObservers: [any NSObjectProtocol] = []

    static func activate() {
        guard !isActive else { return }
        isActive = true

        let prefs = SwitcherPreferencesManager.shared
        SwitcherPermissionsManager.shared.refresh(force: true)
        WindowActivationHistory.shared.startObserving()
        SwitcherAppIconCache.startObserving()
        SwitcherHotkeyManager.shared.delegate = SwitcherPanelController.shared
        SwitcherHotkeyManager.shared.setShortcutPreference(prefs.shortcut)
        SwitcherStatusItemController.shared.setVisible(prefs.showMenuBarIcon)
        SwitcherPanelController.shared.warmUp()
        startHotkeys()
        startPowerObservers()
        observePreferences()
    }

    static func deactivate() {
        guard isActive else { return }
        isActive = false

        stopPowerObservers()
        stopWaitingForAccessibility()
        SwitcherHotkeyManager.shared.stop()
        SwitcherHotkeyManager.shared.delegate = nil
        SwitcherPanelController.shared.tearDown()
        SwitcherWindowManager.shared.clearCache()
        SwitcherAppIconCache.stopObserving()
        WindowActivationHistory.shared.stopObserving()
        SwitcherStatusItemController.shared.setVisible(false)
    }

    private static func startPowerObservers() {
        guard powerObservers.isEmpty else { return }
        let suspend: @Sendable (Notification) -> Void = { _ in
            Task { @MainActor in
                guard isActive else { return }
                SwitcherPanelController.shared.suspendForSleepOrLock()
            }
        }
        powerObservers = [
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"),
                object: nil,
                queue: .main,
                using: suspend
            ),
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.screensDidSleepNotification,
                object: nil,
                queue: .main,
                using: suspend
            ),
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main,
                using: suspend
            )
        ]
    }

    private static func stopPowerObservers() {
        guard powerObservers.count == 3 else {
            powerObservers.removeAll()
            return
        }
        DistributedNotificationCenter.default().removeObserver(powerObservers[0])
        NSWorkspace.shared.notificationCenter.removeObserver(powerObservers[1])
        NSWorkspace.shared.notificationCenter.removeObserver(powerObservers[2])
        powerObservers.removeAll()
    }

    private static func startHotkeys() {
        guard isActive else { return }
        if SwitcherHotkeyManager.shared.start() {
            stopWaitingForAccessibility()
        } else {
            waitForAccessibility()
        }
    }

    private static func waitForAccessibility() {
        guard accessibilityObservers.isEmpty else { return }
        let retry: @Sendable (Notification) -> Void = { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                SwitcherPermissionsManager.shared.refresh(force: true)
                startHotkeys()
            }
        }
        accessibilityObservers = [
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.accessibility.api"),
                object: nil,
                queue: .main,
                using: retry
            ),
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main,
                using: retry
            )
        ]
    }

    private static func stopWaitingForAccessibility() {
        guard !accessibilityObservers.isEmpty else { return }
        DistributedNotificationCenter.default().removeObserver(accessibilityObservers[0])
        NotificationCenter.default.removeObserver(accessibilityObservers[1])
        accessibilityObservers.removeAll()
    }

    private static func observePreferences() {
        guard !isObservingPreferences else { return }
        isObservingPreferences = true
        withObservationTracking {
            let prefs = SwitcherPreferencesManager.shared
            _ = prefs.shortcut
            _ = prefs.showMenuBarIcon
        } onChange: {
            Task { @MainActor in
                isObservingPreferences = false
                guard isActive else { return }
                let prefs = SwitcherPreferencesManager.shared
                SwitcherHotkeyManager.shared.setShortcutPreference(prefs.shortcut)
                SwitcherStatusItemController.shared.setVisible(prefs.showMenuBarIcon)
                observePreferences()
            }
        }
    }
}
