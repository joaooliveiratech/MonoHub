import AppKit
import ApplicationServices
import Observation

/// Horizontal extent of a single menu bar element (app menu title or status item)
/// in global Accessibility coordinates (top-left origin, points).
nonisolated struct MenuBarItemSpan: Sendable, Equatable {
    let minX: CGFloat
    let maxX: CGFloat
}

/// Keeps the closed Dynamic Island wings on a physical MacBook notch from colliding with
/// menu bar content (app menus, status items and the macOS 27 `»` overflow chevron).
///
/// Like the best notch apps, the island only grows into genuinely free menu bar space:
/// the monitor reads the real menu bar layout through Accessibility and publishes, per
/// notched screen, the widest symmetric wing that still leaves a clean gap on both sides.
///
/// Zero-cost when disabled: no observers, no timers, no AX traffic. Suspends while the
/// display sleeps / the session is locked, and is a no-op without Accessibility permission.
@Observable
@MainActor
final class MenuBarSafeAreaMonitor {
    static let shared = MenuBarSafeAreaMonitor()

    /// Clean gap kept between the island silhouette (including its top ears) and menu bar content.
    nonisolated static let clearance: CGFloat = 6
    /// Reserved width for the macOS 27 overflow chevron when items are hidden but the chevron
    /// itself is not exposed through Accessibility.
    nonisolated static let overflowChevronAllowance: CGFloat = 24

    /// Maximum wing width (points, per side, excluding ears) keyed by screen identity.
    private(set) var wingCaps: [String: CGFloat] = [:]

    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var statusItemPIDs: Set<pid_t> = []
    @ObservationIgnored private var lastFullScan: Date = .distantPast
    @ObservationIgnored private var needsFullScan = true

    private init() {}

    // MARK: - Public API

    nonisolated static func screenKey(for frame: CGRect) -> String {
        "\(Int(frame.minX.rounded())):\(Int(frame.minY.rounded())):\(Int(frame.width.rounded()))"
    }

    /// Wing limit for the given notch geometry, or `nil` when unconstrained/unknown.
    func wingCap(for geometry: ScreenNotchGeometry) -> CGFloat? {
        guard geometry.hasHardwareNotch else { return nil }
        return wingCaps[Self.screenKey(for: geometry.screenFrame)]
    }

    func sync() {
        let controller = NotchWindowController.shared
        let shouldRun = controller.isActive
            && NotchPreferences.shared.avoidMenuBarItems
            && !controller.isDisplayAsleep
            && !AppExclusionManager.shared.isSuppressed
            && NSScreen.screens.contains { $0.safeAreaInsets.top > 0 }
        if shouldRun {
            start()
            syncPolling()
        } else {
            stop()
        }
    }

    func syncPolling() {
        guard isRunning else { return }
        let controller = NotchWindowController.shared
        let shouldPoll = !controller.isDisplayAsleep
            && !AppExclusionManager.shared.isSuppressed
            && !controller.isExpanded
        if shouldPoll {
            guard pollTask == nil else { return }
            pollTask = Task { [weak self] in
                while !Task.isCancelled {
                    self?.requestScan(full: false, delay: .zero)
                    let interval: Int = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 15
                    try? await Task.sleep(for: .seconds(interval), tolerance: .seconds(4))
                }
            }
        } else {
            pollTask?.cancel()
            pollTask = nil
            scanTask?.cancel()
            scanTask = nil
        }
    }

    // MARK: - Lifecycle

    private func start() {
        guard !isRunning else { return }
        isRunning = true
        needsFullScan = true

        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                MenuBarSafeAreaMonitor.shared.requestScan(full: true, delay: .milliseconds(700))
            }
        })
        observers.append(workspace.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            let terminatedPID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated {
                let monitor = MenuBarSafeAreaMonitor.shared
                if let terminatedPID {
                    monitor.statusItemPIDs.remove(terminatedPID)
                }
                monitor.requestScan(full: false, delay: .milliseconds(450))
            }
        })
        observers.append(workspace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                MenuBarSafeAreaMonitor.shared.requestScan(full: false, delay: .milliseconds(250))
            }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                MenuBarSafeAreaMonitor.shared.requestScan(full: true, delay: .milliseconds(400))
            }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let monitor = MenuBarSafeAreaMonitor.shared
                monitor.pollTask?.cancel()
                monitor.pollTask = nil
                monitor.syncPolling()
            }
        })

        syncPolling()
    }

    private func stop() {
        guard isRunning else { return }
        isRunning = false
        pollTask?.cancel()
        pollTask = nil
        scanTask?.cancel()
        scanTask = nil
        let workspace = NSWorkspace.shared.notificationCenter
        for observer in observers {
            workspace.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        statusItemPIDs.removeAll()
        if !wingCaps.isEmpty {
            wingCaps = [:]
        }
    }

    // MARK: - Scanning

    private func requestScan(full: Bool, delay: Duration) {
        guard isRunning else { return }
        if full { needsFullScan = true }
        guard !NotchWindowController.shared.isDisplayAsleep,
              !AppExclusionManager.shared.isSuppressed,
              !NotchWindowController.shared.isExpanded else { return }
        guard AXIsProcessTrusted() else {
            if !wingCaps.isEmpty { wingCaps = [:] }
            return
        }

        let doFull = needsFullScan || statusItemPIDs.isEmpty

        let candidatePIDs: [pid_t] = doFull
            ? NSWorkspace.shared.runningApplications.map(\.processIdentifier)
            : Array(statusItemPIDs)
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? 0
        let targets: [ScanTarget] = NSScreen.screens.compactMap { screen in
            guard screen.safeAreaInsets.top > 0 else { return nil }
            let frame = screen.frame
            let leftWidth = screen.auxiliaryTopLeftArea?.width ?? 0
            let rightWidth = screen.auxiliaryTopRightArea?.width ?? 0
            guard leftWidth > 0, rightWidth > 0 else { return nil }
            let bandTop = primaryMaxY - frame.maxY
            return ScanTarget(
                key: Self.screenKey(for: frame),
                notchMinX: frame.minX + leftWidth,
                notchMaxX: frame.maxX - rightWidth,
                bandTop: bandTop,
                bandBottom: bandTop + max(screen.safeAreaInsets.top, 24)
            )
        }
        guard !targets.isEmpty else {
            if !wingCaps.isEmpty { wingCaps = [:] }
            return
        }
        let earRadius = NotchPreferences.shared.closedTopCornerRadius

        scanTask?.cancel()
        scanTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled else { return }
            let result = await Task.detached(priority: .utility) {
                Self.scan(pids: candidatePIDs, frontmostPID: frontmostPID, targets: targets)
            }.value
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.apply(result, targets: targets, earRadius: earRadius, wasFull: doFull)
        }
    }

    private func apply(_ result: ScanResult, targets: [ScanTarget], earRadius: CGFloat, wasFull: Bool) {
        if wasFull {
            needsFullScan = false
            lastFullScan = Date()
            statusItemPIDs = result.statusItemPIDs
        } else {
            statusItemPIDs.formUnion(result.statusItemPIDs)
        }
        var caps: [String: CGFloat] = [:]
        for target in targets {
            if let cap = Self.symmetricWingCap(
                notchMinX: target.notchMinX,
                notchMaxX: target.notchMaxX,
                items: result.spans[target.key] ?? [],
                earRadius: earRadius
            ) {
                // Quantize to avoid re-layout churn from sub-point jitter.
                caps[target.key] = (cap / 2).rounded(.down) * 2
            }
        }
        if caps != wingCaps {
            wingCaps = caps
        }
    }

    // MARK: - Pure layout math

    /// Widest symmetric wing (per side, excluding ears) that keeps `clearance` points between
    /// the island silhouette and the nearest menu bar element on either side of the notch.
    /// Returns `nil` when no menu bar element constrains the island.
    nonisolated static func symmetricWingCap(
        notchMinX: CGFloat,
        notchMaxX: CGFloat,
        items: [MenuBarItemSpan],
        earRadius: CGFloat,
        clearance: CGFloat = MenuBarSafeAreaMonitor.clearance,
        chevronAllowance: CGFloat = MenuBarSafeAreaMonitor.overflowChevronAllowance
    ) -> CGFloat? {
        var leftEdge: CGFloat?
        var rightEdge: CGFloat?
        var hasHiddenItems = false
        let tolerance: CGFloat = 1

        for item in items where item.maxX > item.minX {
            if item.maxX <= notchMinX + tolerance {
                leftEdge = max(leftEdge ?? -.infinity, item.maxX)
            } else if item.minX >= notchMaxX - tolerance {
                rightEdge = min(rightEdge ?? .infinity, item.minX)
            } else {
                // Laid out under the camera housing: macOS 27 moved it into the `»` overflow.
                hasHiddenItems = true
            }
        }

        var limits: [CGFloat] = []
        if let leftEdge {
            limits.append(notchMinX - leftEdge)
        }
        if let rightEdge {
            var free = rightEdge - notchMaxX
            if hasHiddenItems {
                free -= chevronAllowance
            }
            limits.append(free)
        } else if hasHiddenItems {
            limits.append(chevronAllowance)
        }
        guard let tightest = limits.min() else { return nil }
        return max(0, tightest - earRadius - clearance)
    }

    // MARK: - Accessibility scan (off main thread)

    nonisolated struct ScanTarget: Sendable {
        let key: String
        let notchMinX: CGFloat
        let notchMaxX: CGFloat
        let bandTop: CGFloat
        let bandBottom: CGFloat
    }

    nonisolated struct ScanResult: Sendable {
        var spans: [String: [MenuBarItemSpan]] = [:]
        var statusItemPIDs: Set<pid_t> = []
    }

    nonisolated private static func scan(pids: [pid_t], frontmostPID: pid_t?, targets: [ScanTarget]) -> ScanResult {
        var result = ScanResult()
        var allPIDs = Set(pids)
        if let frontmostPID { allPIDs.insert(frontmostPID) }

        for pid in allPIDs {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.08)

            var frames = children(of: app, attribute: "AXExtrasMenuBar").compactMap(frame(of:))
            if !frames.isEmpty {
                result.statusItemPIDs.insert(pid)
            }
            if pid == frontmostPID {
                frames += children(of: app, attribute: kAXMenuBarAttribute).compactMap(frame(of:))
            }

            for rect in frames where rect.width > 0 && rect.height > 0 {
                for target in targets where rect.midY >= target.bandTop - 2 && rect.midY <= target.bandBottom + 2 {
                    result.spans[target.key, default: []].append(MenuBarItemSpan(minX: rect.minX, maxX: rect.maxX))
                }
            }
        }
        return result
    }

    nonisolated private static func children(of element: AXUIElement, attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return [] }
        let container = value as! AXUIElement
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(container, kAXChildrenAttribute as CFString, &kids) == .success else { return [] }
        return (kids as? [AXUIElement]) ?? []
    }

    nonisolated private static func frame(of element: AXUIElement) -> CGRect? {
        var posValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let posValue, let sizeValue,
              CFGetTypeID(posValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posValue as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
