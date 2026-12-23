import AppKit
import CoreGraphics
import Foundation
import IOKit.ps
import Observation

nonisolated struct IdleInteractionSnapshot: Equatable, Sendable {
    let phase: Double
    let ambientTime: Double
    let energy: Double
    let typingEnergy: Double
    let strokeCount: Int
    let isTypingNow: Bool
    let isActiveNow: Bool
    let isVisible: Bool
}

@Observable
@MainActor
final class IdleInteractionMonitor {
    static let shared = IdleInteractionMonitor()

    private(set) var isInteracting: Bool = false
    private(set) var tickDate: Date = Date()

    @ObservationIgnored private(set) var strokeCount: Int = 0
    @ObservationIgnored private(set) var energy: Double = 0.0
    @ObservationIgnored private(set) var typingEnergy: Double = 0.0

    @ObservationIgnored private let startTimestamp: TimeInterval = Date().timeIntervalSinceReferenceDate
    @ObservationIgnored private var lastTickTimestamp: TimeInterval = Date().timeIntervalSinceReferenceDate
    @ObservationIgnored private var lastKeyBoostTimestamp: TimeInterval = 0
    @ObservationIgnored private var lastAnyBoostTimestamp: TimeInterval = 0

    @ObservationIgnored private var continuousPhase: Double = 0.0
    @ObservationIgnored private var interactivePhase: Double = 0.0

    @ObservationIgnored private var localMonitor: Any?
    @ObservationIgnored private var globalMonitor: Any?
    @ObservationIgnored private var localMouseMonitor: Any?
    @ObservationIgnored private var globalMouseMonitor: Any?
    @ObservationIgnored private var powerStateObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var thermalStateObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var idleTimer: Timer?
    @ObservationIgnored private var renderTimer: Timer?
    @ObservationIgnored private var currentRenderInterval: TimeInterval = 0
    @ObservationIgnored private var lastPowerCheckTimestamp: TimeInterval = 0
    @ObservationIgnored private var cachedOnACPower: Bool = true
    @ObservationIgnored private var activeViewCount: Int = 0
    @ObservationIgnored private var previewViewCount: Int = 0
    @ObservationIgnored private var burstTask: Task<Void, Never>?
    @ObservationIgnored private var isMonitoring = false

    private static let sleepAfterIdle: TimeInterval = 1.2

    private init() {}

    var hasInstalledEventMonitors: Bool {
        localMonitor != nil || globalMonitor != nil || localMouseMonitor != nil || globalMouseMonitor != nil
    }

    func ensureStarted() {
        guard !isMonitoring, !AppInfo.isRunningTests else { return }
        guard NotchPreferences.shared.idleAnimation != .none else { return }
        guard !NotchWindowController.shared.isDisplayAsleep, !AppExclusionManager.shared.isSuppressed else { return }
        isMonitoring = true
        lastTickTimestamp = Date().timeIntervalSinceReferenceDate

        powerStateObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncRenderTimer()
            }
        }

        thermalStateObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncRenderTimer()
            }
        }

        syncInteractionMonitors()
        syncRenderTimer()
    }

    func syncInteractionMonitors() {
        guard isMonitoring, !AppInfo.isRunningTests else {
            removeEventMonitors()
            return
        }
        let needsInputMonitors = NotchPreferences.shared.idleAnimation != .none
            && NotchPreferences.shared.idleInteractionMode != .alwaysActive
            && !NotchWindowController.shared.isDisplayAsleep
            && !AppExclusionManager.shared.isSuppressed
            && (!NotchWindowController.shared.isExpanded || previewViewCount > 0)

        if needsInputMonitors {
            installEventMonitorsIfNeeded()
        } else {
            removeEventMonitors()
        }
    }

    private func installEventMonitorsIfNeeded() {
        guard localMonitor == nil else { return }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.recordKeyFromMonitor()
            }
            return event
        }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recordKeyFromMonitor()
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.recordMouseFromMonitor()
            }
            return event
        }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recordMouseFromMonitor()
            }
        }
    }

    private func removeEventMonitors() {
        for monitor in [localMonitor, globalMonitor, localMouseMonitor, globalMouseMonitor] {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
        localMonitor = nil
        globalMonitor = nil
        localMouseMonitor = nil
        globalMouseMonitor = nil
    }

    func stop() {
        guard isMonitoring else { return }
        isMonitoring = false
        burstTask?.cancel()
        burstTask = nil
        cancelIdleTimer()
        stopRenderTimer()
        removeEventMonitors()
        if let powerStateObserver {
            NotificationCenter.default.removeObserver(powerStateObserver)
            self.powerStateObserver = nil
        }
        if let thermalStateObserver {
            NotificationCenter.default.removeObserver(thermalStateObserver)
            self.thermalStateObserver = nil
        }
        energy = 0
        typingEnergy = 0
        if isInteracting { isInteracting = false }
    }

    func registerActiveView(isPreview: Bool = false) {
        if isPreview {
            previewViewCount += 1
        } else {
            activeViewCount += 1
        }
        syncInteractionMonitors()
        syncRenderTimer()
    }

    func unregisterActiveView(isPreview: Bool = false) {
        if isPreview {
            previewViewCount = max(0, previewViewCount - 1)
        } else {
            activeViewCount = max(0, activeViewCount - 1)
        }
        syncInteractionMonitors()
        syncRenderTimer()
    }

    nonisolated static func recommendedFrameInterval(
        mode: NotchIdleInteractionMode,
        isInteracting: Bool,
        isLowPowerMode: Bool,
        isOnACPower: Bool,
        thermalState: ProcessInfo.ThermalState
    ) -> TimeInterval {
        let isConstrained = isLowPowerMode || thermalState == .serious || thermalState == .critical
        if isConstrained {
            // 12 FPS under Low Power Mode or thermal pressure: smooth enough while conserving energy
            return 1.0 / 12.0
        }
        if mode == .alwaysActive || isInteracting {
            // 30 FPS on AC power, 20 FPS on battery: fluid motion with minimal CPU/GPU wakeups
            return isOnACPower ? (1.0 / 30.0) : (1.0 / 20.0)
        }
        return 1.0 / 12.0
    }

    private func isOnACPower() -> Bool {
        if BatteryManager.shared.isMonitoring {
            return BatteryManager.shared.batteryInfo.isPluggedIn
        }
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastPowerCheckTimestamp < 15.0 {
            return cachedOnACPower
        }
        lastPowerCheckTimestamp = now
        if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let type = IOPSGetProvidingPowerSourceType(snapshot)?.takeRetainedValue() as String? {
            cachedOnACPower = (type == kIOPSACPowerValue)
        } else {
            cachedOnACPower = true
        }
        return cachedOnACPower
    }

    func syncRenderTimer() {
        let hasNotchView = activeViewCount > 0 && !NotchWindowController.shared.isExpanded
        let hasPreviewView = previewViewCount > 0
        guard isMonitoring,
              !AppInfo.isRunningTests,
              hasNotchView || hasPreviewView,
              NotchPreferences.shared.idleAnimation != .none,
              !NotchWindowController.shared.isDisplayAsleep,
              !AppExclusionManager.shared.isSuppressed else {
            stopRenderTimer()
            return
        }
        let mode = NotchPreferences.shared.idleInteractionMode
        guard mode == .alwaysActive || isInteracting else {
            stopRenderTimer()
            return
        }
        let processInfo = ProcessInfo.processInfo
        let desiredInterval = Self.recommendedFrameInterval(
            mode: mode,
            isInteracting: isInteracting,
            isLowPowerMode: processInfo.isLowPowerModeEnabled,
            isOnACPower: isOnACPower(),
            thermalState: processInfo.thermalState
        )
        if let timer = renderTimer, timer.isValid, abs(currentRenderInterval - desiredInterval) < 0.001 {
            return
        }
        stopRenderTimer()
        currentRenderInterval = desiredInterval
        lastTickTimestamp = Date().timeIntervalSinceReferenceDate
        let timer = Timer(timeInterval: desiredInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let nowDate = Date()
                self.advancePhases(to: nowDate.timeIntervalSinceReferenceDate)
                self.tickDate = nowDate
            }
        }
        // Tight tolerance prevents visible frame pacing jitter while still allowing macOS coalescing
        timer.tolerance = min(0.008, desiredInterval * 0.12)
        RunLoop.main.add(timer, forMode: .common)
        renderTimer = timer
    }

    private func stopRenderTimer() {
        renderTimer?.invalidate()
        renderTimer = nil
        currentRenderInterval = 0
    }

    private func cancelIdleTimer() {
        idleTimer?.invalidate()
        idleTimer = nil
    }

    private func scheduleIdleSleep() {
        guard isMonitoring, !AppInfo.isRunningTests else { return }
        let now = Date().timeIntervalSinceReferenceDate
        let elapsed = max(0.0, now - lastAnyBoostTimestamp)
        let remaining = max(0.1, Self.sleepAfterIdle - elapsed)
        let targetDate = Date(timeIntervalSinceNow: remaining)
        if let timer = idleTimer, timer.isValid {
            timer.fireDate = targetDate
            return
        }
        let timer = Timer(timeInterval: remaining, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkIdleSleep()
            }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    private func checkIdleSleep() {
        idleTimer = nil
        guard isMonitoring else { return }
        let now = Date().timeIntervalSinceReferenceDate
        let elapsed = max(0.0, now - lastAnyBoostTimestamp)
        if elapsed < Self.sleepAfterIdle {
            scheduleIdleSleep()
            return
        }
        advancePhases(to: now)
        energy = 0
        typingEnergy = 0
        if isInteracting {
            isInteracting = false
            tickDate = Date()
            syncRenderTimer()
        }
    }

    private func recordKeyFromMonitor() {
        guard !NotchWindowController.shared.isDisplayAsleep, !AppExclusionManager.shared.isSuppressed else { return }
        let now = Date().timeIntervalSinceReferenceDate
        advancePhases(to: now)
        if now - lastKeyBoostTimestamp > 0.025 {
            strokeCount &+= 1
            lastKeyBoostTimestamp = now
        }
        typingEnergy = min(1.0, max(typingEnergy + 0.45, 0.85))
        energy = min(1.0, max(energy + 0.45, 0.85))
        lastAnyBoostTimestamp = now
        if !isInteracting {
            isInteracting = true
            tickDate = Date()
            syncRenderTimer()
        }
        scheduleIdleSleep()
    }

    private func recordMouseFromMonitor() {
        guard !NotchWindowController.shared.isDisplayAsleep, !AppExclusionManager.shared.isSuppressed else { return }
        let now = Date().timeIntervalSinceReferenceDate
        advancePhases(to: now)
        energy = min(1.0, max(energy + 0.28, 0.62))
        lastAnyBoostTimestamp = now
        if !isInteracting {
            isInteracting = true
            tickDate = Date()
            syncRenderTimer()
        }
        scheduleIdleSleep()
    }

    func recordEvent(isKey: Bool = true) {
        let now = Date().timeIntervalSinceReferenceDate
        advancePhases(to: now)

        if isKey {
            strokeCount &+= 1
            lastKeyBoostTimestamp = now
            typingEnergy = min(1.0, max(typingEnergy + 0.48, 0.88))
            energy = min(1.0, max(energy + 0.48, 0.88))
            lastAnyBoostTimestamp = now
        } else {
            energy = min(1.0, max(energy + 0.30, 0.65))
            lastAnyBoostTimestamp = now
        }

        if !isInteracting {
            isInteracting = true
            tickDate = Date()
            syncRenderTimer()
        }
        scheduleIdleSleep()
    }

    func simulateTypingBurst(strokes: Int = 8) {
        ensureStarted()
        burstTask?.cancel()
        recordEvent(isKey: true)
        guard strokes > 1 else { return }
        burstTask = Task { @MainActor [weak self] in
            for _ in 1..<strokes {
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled, let self else { return }
                self.recordEvent(isKey: true)
            }
        }
    }

    private func advancePhases(to now: TimeInterval) {
        let rawDt = max(0.0, now - lastTickTimestamp)
        guard rawDt > 0 else { return }
        let clampedDt = min(0.25, rawDt)
        lastTickTimestamp = now

        let speed = max(0.4, min(2.5, NotchPreferences.shared.idleAnimationSpeed))
        let curEnergy = decayedEnergy(at: now)

        continuousPhase += clampedDt * speed
        let interactiveRate = curEnergy > 0.08 ? (0.55 + curEnergy * 0.55) : 0.16
        interactivePhase += clampedDt * speed * interactiveRate
    }

    private func decayedEnergy(at now: TimeInterval) -> Double {
        let elapsed = max(0.0, now - lastAnyBoostTimestamp)
        if elapsed < 0.28 {
            return energy
        } else if elapsed < 1.15 {
            let factor = 1.0 - ((elapsed - 0.28) / 0.87)
            return max(0.0, energy * max(0.0, factor))
        } else {
            return 0.0
        }
    }

    private func decayedTypingEnergy(at now: TimeInterval) -> Double {
        let elapsed = max(0.0, now - lastKeyBoostTimestamp)
        if elapsed < 0.24 {
            return typingEnergy
        } else if elapsed < 0.65 {
            let factor = 1.0 - ((elapsed - 0.24) / 0.41)
            return max(0.0, typingEnergy * max(0.0, factor))
        } else {
            return 0.0
        }
    }

    func snapshot(
        at date: Date,
        mode: NotchIdleInteractionMode,
        speedMultiplier: Double = 1.0
    ) -> IdleInteractionSnapshot {
        let now = date.timeIntervalSinceReferenceDate
        let ambient = max(0.0, now - startTimestamp)
        let rawExtraDt = max(0.0, now - lastTickTimestamp)
        let speed = max(0.4, min(2.5, speedMultiplier))

        if mode == .alwaysActive {
            let extraDt = min(0.25, rawExtraDt)
            let phase = continuousPhase + extraDt * speed
            let syntheticStrokes = Int(phase * 5.5)
            return IdleInteractionSnapshot(
                phase: phase,
                ambientTime: ambient,
                energy: 1.0,
                typingEnergy: 1.0,
                strokeCount: syntheticStrokes,
                isTypingNow: true,
                isActiveNow: true,
                isVisible: true
            )
        }

        let curEnergy = decayedEnergy(at: now)
        let curTyping = decayedTypingEnergy(at: now)
        let interactiveRate = curEnergy > 0.08 ? (0.55 + curEnergy * 0.55) : 0.16
        let extraDt = min(30.0, rawExtraDt)
        let phase = interactivePhase + extraDt * speed * interactiveRate
        let typingNow = curTyping > 0.12
        let activeNow = curEnergy > 0.10 || typingNow
        let visible = (mode == .onlyWhenTyping) ? (curEnergy > 0.04 || curTyping > 0.04) : true

        return IdleInteractionSnapshot(
            phase: phase,
            ambientTime: ambient,
            energy: curEnergy,
            typingEnergy: curTyping,
            strokeCount: strokeCount,
            isTypingNow: typingNow,
            isActiveNow: activeNow,
            isVisible: visible
        )
    }
}
