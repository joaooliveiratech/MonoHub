import AppKit
import CoreGraphics

final class WindowActivationHistory {
    static let shared = WindowActivationHistory()

    private static let limit = 256

    private var clock: UInt64 = 0
    private var windowTicks: [CGWindowID: UInt64] = [:]
    private var appTicks: [pid_t: UInt64] = [:]

    private var activationObserver: (any NSObjectProtocol)?
    private var terminationObserver: (any NSObjectProtocol)?

    private init() {}

    func startObserving() {
        guard activationObserver == nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        activationObserver = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            let key = NSWorkspace.applicationUserInfoKey
            guard let app = notification.userInfo?[key] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            let frontWindowID = SwitcherWindowManager.frontmostWindowID(for: pid)
            MainActor.assumeIsolated {
                if let frontWindowID {
                    WindowActivationHistory.shared.record(windowID: frontWindowID, pid: pid)
                } else {
                    WindowActivationHistory.shared.record(pid: pid)
                }
            }
        }
        terminationObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            let key = NSWorkspace.applicationUserInfoKey
            guard let app = notification.userInfo?[key] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated {
                WindowActivationHistory.shared.forget(pid: pid)
            }
        }
    }

    func stopObserving() {
        let center = NSWorkspace.shared.notificationCenter
        if let activationObserver { center.removeObserver(activationObserver) }
        if let terminationObserver { center.removeObserver(terminationObserver) }
        activationObserver = nil
        terminationObserver = nil
        clock = 0
        windowTicks.removeAll()
        appTicks.removeAll()
    }

    private func nextTick() -> UInt64 {
        clock &+= 1
        return clock
    }

    func record(window: WindowInfo) {
        record(windowID: window.id, pid: window.pid)
    }

    func record(windowID: CGWindowID, pid: pid_t) {
        let tick = nextTick()
        windowTicks[windowID] = tick
        appTicks[pid] = tick
        trimIfNeeded()
    }

    func record(pid: pid_t) {
        let tick = nextTick()
        appTicks[pid] = tick
        trimIfNeeded()
    }

    func forget(windowID: CGWindowID) {
        windowTicks.removeValue(forKey: windowID)
    }

    func forget(pid: pid_t) {
        appTicks.removeValue(forKey: pid)
    }

    func prune(keeping liveWindowIDs: Set<CGWindowID>, livePIDs: Set<pid_t>) {
        guard windowTicks.count > Self.limit / 2 || appTicks.count > Self.limit / 2 else { return }
        windowTicks = windowTicks.filter { liveWindowIDs.contains($0.key) }
        appTicks = appTicks.filter { livePIDs.contains($0.key) }
    }

    private func trimIfNeeded() {
        if windowTicks.count > Self.limit {
            let sorted = windowTicks.sorted { $0.value > $1.value }.prefix(Self.limit)
            windowTicks = Dictionary(uniqueKeysWithValues: sorted.map { ($0.key, $0.value) })
        }
        if appTicks.count > Self.limit {
            let sorted = appTicks.sorted { $0.value > $1.value }.prefix(Self.limit)
            appTicks = Dictionary(uniqueKeysWithValues: sorted.map { ($0.key, $0.value) })
        }
    }

    func ordered(_ windows: [WindowInfo]) -> [WindowInfo] {
        guard windows.count > 1, !windowTicks.isEmpty || !appTicks.isEmpty else { return windows }

        // The first window seen for each PID in CGWindowList order is that app's frontmost window.
        // If the user activated an app externally without a specific window tick, its frontmost
        // window inherits the app's activation tick while secondary windows keep their own ticks.
        var frontmostOffsetByPID: [pid_t: Int] = [:]
        frontmostOffsetByPID.reserveCapacity(windows.count)
        for (offset, window) in windows.enumerated() where !window.isMinimized {
            if frontmostOffsetByPID[window.pid] == nil {
                frontmostOffsetByPID[window.pid] = offset
            }
        }

        func effectiveTick(for window: WindowInfo, offset: Int) -> UInt64 {
            let wTick = windowTicks[window.id] ?? 0
            let aTick = appTicks[window.pid] ?? 0
            if frontmostOffsetByPID[window.pid] == offset {
                return max(wTick, aTick)
            }
            return wTick
        }

        return windows.enumerated()
            .sorted { lhs, rhs in
                let leftTick = effectiveTick(for: lhs.element, offset: lhs.offset)
                let rightTick = effectiveTick(for: rhs.element, offset: rhs.offset)
                if leftTick != rightTick { return leftTick > rightTick }

                let leftAppTick = appTicks[lhs.element.pid] ?? 0
                let rightAppTick = appTicks[rhs.element.pid] ?? 0
                if leftAppTick != rightAppTick { return leftAppTick > rightAppTick }

                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}
