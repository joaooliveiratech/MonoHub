import AppKit
import CoreGraphics
import Foundation
import IOKit.ps

@MainActor
final class SmartPauseMonitor {
    private var isRunning = false
    private var workspaceObservers: [any NSObjectProtocol] = []
    private var distributedObservers: [any NSObjectProtocol] = []
    private var notificationObservers: [any NSObjectProtocol] = []
    private var powerRunLoopSource: CFRunLoopSource?
    private var occlusionTimer: Timer?
    private var lastEmittedSnapshot: PowerEnvironmentSnapshot?

    private(set) var snapshot = PowerEnvironmentSnapshot()
    var onSnapshotChanged: ((PowerEnvironmentSnapshot) -> Void)?

    func start(coverageThreshold: Double, occlusionEnabled: Bool) {
        guard !isRunning else { return }
        isRunning = true
        self.coverageThreshold = coverageThreshold
        self.occlusionEnabled = occlusionEnabled

        let wsCenter = NSWorkspace.shared.notificationCenter
        let distCenter = DistributedNotificationCenter.default()
        let defaultCenter = NotificationCenter.default

        workspaceObservers.append(wsCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.snapshot.isDisplayAsleep = true
                self?.emit()
            }
        })

        workspaceObservers.append(wsCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.snapshot.isDisplayAsleep = false
                self?.refreshAll()
            }
        })

        workspaceObservers.append(wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.snapshot.isDisplayAsleep = true
                self?.emit()
            }
        })

        workspaceObservers.append(wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.snapshot.isDisplayAsleep = false
                self?.refreshAll()
            }
        })

        workspaceObservers.append(wsCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshOcclusion()
            }
        })

        workspaceObservers.append(wsCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshOcclusion()
            }
        })

        distributedObservers.append(distCenter.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.snapshot.isScreenLocked = true
                self?.emit()
            }
        })

        distributedObservers.append(distCenter.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.snapshot.isScreenLocked = false
                self?.refreshAll()
            }
        })

        notificationObservers.append(defaultCenter.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshPowerAndThermal()
            }
        })

        notificationObservers.append(defaultCenter.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshPowerAndThermal()
            }
        })

        // Event-driven IOKit battery/AC change notifications (zero polling)
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<SmartPauseMonitor>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in
                guard monitor.isRunning else { return }
                monitor.refreshPowerAndThermal()
            }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            powerRunLoopSource = source
        }

        syncOcclusionTimer()
        refreshAll()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        occlusionTimer?.invalidate()
        occlusionTimer = nil
        lastEmittedSnapshot = nil

        if let powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerRunLoopSource, .commonModes)
            self.powerRunLoopSource = nil
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers { wsCenter.removeObserver(obs) }
        workspaceObservers.removeAll()

        let distCenter = DistributedNotificationCenter.default()
        for obs in distributedObservers { distCenter.removeObserver(obs) }
        distributedObservers.removeAll()

        let defaultCenter = NotificationCenter.default
        for obs in notificationObservers { defaultCenter.removeObserver(obs) }
        notificationObservers.removeAll()
    }

    func setUserPaused(_ paused: Bool) {
        snapshot.isUserPaused = paused
        emit()
    }

    func updateOcclusionConfig(enabled: Bool, threshold: Double) {
        occlusionEnabled = enabled
        coverageThreshold = max(0.5, min(1.0, threshold))
        if isRunning {
            syncOcclusionTimer()
            refreshOcclusion()
        }
    }

    private func syncOcclusionTimer() {
        occlusionTimer?.invalidate()
        occlusionTimer = nil
        guard isRunning, occlusionEnabled else { return }

        // Coalesced low-frequency fallback (6s with 2s tolerance) only while occlusion checks are enabled
        let timer = Timer.scheduledTimer(withTimeInterval: 6.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning, self.occlusionEnabled,
                      !self.snapshot.isUserPaused,
                      !self.snapshot.isDisplayAsleep,
                      !self.snapshot.isScreenLocked else {
                    return
                }
                self.refreshOcclusion()
            }
        }
        timer.tolerance = 2.0
        occlusionTimer = timer
    }

    func refreshAll() {
        refreshPowerAndThermal(emitImmediately: false)
        refreshOcclusion(emitImmediately: false)
        emit()
    }

    private var coverageThreshold: Double = 0.85
    private var occlusionEnabled: Bool = true

    private func refreshPowerAndThermal(emitImmediately: Bool = true) {
        let info = ProcessInfo.processInfo
        snapshot.isLowPowerMode = info.isLowPowerModeEnabled
        snapshot.thermalState = info.thermalState

        let battery = Self.readBatteryState()
        snapshot.isOnBattery = battery.isOnBattery
        snapshot.batteryPercent = battery.percent

        if emitImmediately {
            emit()
        }
    }

    private func refreshOcclusion(emitImmediately: Bool = true) {
        guard occlusionEnabled else {
            if !snapshot.occludedDisplayIDs.isEmpty || snapshot.anyDisplayOccluded {
                snapshot.occludedDisplayIDs = []
                snapshot.anyDisplayOccluded = false
                if emitImmediately { emit() }
            }
            return
        }

        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            snapshot.occludedDisplayIDs = []
            snapshot.anyDisplayOccluded = false
            if emitImmediately { emit() }
            return
        }

        let mainHeight = screens.first?.frame.height ?? 0
        let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []

        let ownPID = ProcessInfo.processInfo.processIdentifier
        var windowRects: [CGRect] = []

        for entry in windowList {
            let layer = (entry[kCGWindowLayer as String] as? Int) ?? 0
            guard layer == 0 else { continue }

            let alpha = (entry[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0.85 else { continue }

            let ownerPID = (entry[kCGWindowOwnerPID as String] as? Int32) ?? 0
            let ownerName = (entry[kCGWindowOwnerName as String] as? String) ?? ""
            if ownerName == "Window Server" || ownerName == "Dock" || ownerName == "Wallpaper" {
                continue
            }

            if let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
               let cgRect = CGRect(dictionaryRepresentation: boundsDict),
               cgRect.width > 120, cgRect.height > 120 {
                // Convert Quartz top-left coordinates to AppKit bottom-left coordinates
                let appKitY = mainHeight - cgRect.origin.y - cgRect.height
                let appKitRect = CGRect(x: cgRect.origin.x, y: appKitY, width: cgRect.width, height: cgRect.height)

                // Ignore tiny floating helper panels from MonoHub itself, but allow MonoHub's main window to occlude
                if ownerPID == ownPID && appKitRect.width < 500 && appKitRect.height < 400 {
                    continue
                }
                windowRects.append(appKitRect)
            }
        }

        var occluded = Set<String>()
        for screen in screens {
            let displayID = WallpaperWindowController.displayIdentifier(for: screen)
            if Self.isDisplayOccluded(
                displayFrame: screen.visibleFrame,
                windowRects: windowRects,
                threshold: coverageThreshold
            ) {
                occluded.insert(displayID)
            }
        }

        snapshot.occludedDisplayIDs = occluded
        snapshot.anyDisplayOccluded = !occluded.isEmpty

        if emitImmediately {
            emit()
        }
    }

    private func emit() {
        guard snapshot != lastEmittedSnapshot else { return }
        lastEmittedSnapshot = snapshot
        onSnapshotChanged?(snapshot)
    }

    nonisolated static func isDisplayOccluded(
        displayFrame: CGRect,
        windowRects: [CGRect],
        threshold: Double
    ) -> Bool {
        let displayArea = displayFrame.width * displayFrame.height
        guard displayArea > 1 else { return false }

        // Pre-filter to windows that actually intersect this display (huge win on multi-monitor)
        var overlappingRects: [CGRect] = []
        overlappingRects.reserveCapacity(min(windowRects.count, 16))
        var maxPossibleArea: CGFloat = 0

        for rect in windowRects {
            let inter = displayFrame.intersection(rect)
            guard !inter.isNull, inter.width > 0, inter.height > 0 else { continue }
            let area = inter.width * inter.height
            // Fast path: single window covers >= threshold of the display
            if Double(area / displayArea) >= threshold {
                return true
            }
            overlappingRects.append(inter)
            maxPossibleArea += area
        }

        // Fast reject: even if non-overlapping, total area cannot reach threshold
        guard !overlappingRects.isEmpty, Double(maxPossibleArea / displayArea) >= threshold else {
            return false
        }

        // Grid approximation (10x10) for tiled multi-window coverage with early exit
        let cols = 10
        let rows = 10
        let totalCells = cols * rows
        let requiredCells = Int((threshold * Double(totalCells)).rounded(.up))
        let cellW = displayFrame.width / CGFloat(cols)
        let cellH = displayFrame.height / CGFloat(rows)
        var coveredCells = 0
        var inspectedCells = 0

        for r in 0..<rows {
            let py = displayFrame.minY + (CGFloat(r) + 0.5) * cellH
            for c in 0..<cols {
                let pt = CGPoint(
                    x: displayFrame.minX + (CGFloat(c) + 0.5) * cellW,
                    y: py
                )
                if overlappingRects.contains(where: { $0.contains(pt) }) {
                    coveredCells += 1
                    if coveredCells >= requiredCells {
                        return true
                    }
                }
                inspectedCells += 1
                let remaining = totalCells - inspectedCells
                if coveredCells + remaining < requiredCells {
                    return false
                }
            }
        }

        return coveredCells >= requiredCells
    }

    nonisolated private static func readBatteryState() -> (isOnBattery: Bool, percent: Int) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return (false, 100)
        }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let powerState = desc[kIOPSPowerSourceStateKey] as? String
            let isOnBattery = (powerState == kIOPSBatteryPowerValue)
            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 100
            let maxCap = max(1, desc[kIOPSMaxCapacityKey] as? Int ?? 100)
            let pct = Int((Double(current) / Double(maxCap) * 100.0).rounded())
            return (isOnBattery, max(0, min(100, pct)))
        }

        return (false, 100)
    }
}
