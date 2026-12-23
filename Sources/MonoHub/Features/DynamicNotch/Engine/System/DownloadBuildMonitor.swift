import Darwin
import Foundation
import Observation

nonisolated enum NotchProgressTaskKind: String, Sendable, Equatable {
    case download
    case build
    case conversion

    var iconName: String {
        switch self {
        case .download: return "arrow.down.circle.fill"
        case .build: return "hammer.fill"
        case .conversion: return "wand.and.stars"
        }
    }
}

nonisolated struct NotchProgressTask: Identifiable, Sendable, Equatable {
    let id: String
    let kind: NotchProgressTaskKind
    let title: String
    let progress: Double?
    let detail: String
    let startedAt: Date
    let outputURL: URL?

    var formattedPercent: String? {
        guard let progress else { return nil }
        return "\(Int((min(max(progress, 0), 1) * 100).rounded()))%"
    }
}

nonisolated struct ActiveDownloadSnapshot: Sendable, Equatable {
    let filePath: String
    let finalURL: URL
    let title: String
    let bytesDownloaded: Int64
    let totalBytes: Int64?

    var progress: Double? {
        guard let totalBytes, totalBytes > 0 else { return nil }
        return min(max(Double(bytesDownloaded) / Double(totalBytes), 0.01), 0.99)
    }
}

@Observable
@MainActor
final class DownloadBuildMonitor {
    static let shared = DownloadBuildMonitor()

    private(set) var activeTasks: [NotchProgressTask] = []
    private(set) var isRunning = false

    @ObservationIgnored private let queue = DispatchQueue(label: "com.antigravity.monohub.downloadbuild", qos: .utility)
    @ObservationIgnored private var downloadsSource: (any DispatchSourceFileSystemObject)?
    @ObservationIgnored private var downloadPollTimer: Timer?
    @ObservationIgnored private var buildPollTimer: Timer?
    @ObservationIgnored private var currentBuildPollInterval: TimeInterval = 0
    @ObservationIgnored private var powerStateObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var downloadDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var downloadScanInFlight = false
    @ObservationIgnored private var downloadScanPending = false
    @ObservationIgnored private var buildScanInFlight = false
    @ObservationIgnored private var trackedDownloads: [String: ActiveDownloadSnapshot] = [:]
    @ObservationIgnored private var downloadFirstSeen: [String: Date] = [:]
    @ObservationIgnored private var buildFirstSeen: [String: Date] = [:]
    @ObservationIgnored private var promotedBuilds: [String: Date] = [:]
    @ObservationIgnored private var externalTasks: [String: NotchProgressTask] = [:]
    @ObservationIgnored private var isPaused = false

    /// Minimum duration before a build process is promoted to a Live Activity (ignores quick CLI calls).
    static let minimumBuildDuration: TimeInterval = 4.0

    nonisolated static func recommendedBuildPollInterval(
        hasActiveOrPendingBuild: Bool,
        isLowPowerMode: Bool
    ) -> TimeInterval {
        if isLowPowerMode {
            return hasActiveOrPendingBuild ? 5.0 : 15.0
        }
        return hasActiveOrPendingBuild ? 2.5 : 8.0
    }

    var primaryTask: NotchProgressTask? {
        activeTasks.first
    }

    var hasActiveTasks: Bool {
        !activeTasks.isEmpty
    }

    private init() {}

    func start() {
        guard !isRunning, !AppInfo.isRunningTests else { return }
        isRunning = true
        isPaused = NotchWindowController.shared.isDisplayAsleep || AppExclusionManager.shared.isSuppressed
        registerPowerObserver()
        startDownloadsWatcher()
        if !isPaused {
            scanDownloadsNow()
            scheduleBuildPolling(immediateScan: true)
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        unregisterPowerObserver()
        downloadDebounceTask?.cancel()
        downloadDebounceTask = nil
        downloadScanInFlight = false
        downloadScanPending = false
        buildScanInFlight = false
        stopDownloadsWatcher()
        stopDownloadPolling()
        stopBuildPolling()
        trackedDownloads.removeAll()
        downloadFirstSeen.removeAll()
        buildFirstSeen.removeAll()
        promotedBuilds.removeAll()
        rebuildActiveTasks()
    }

    func setPaused(_ paused: Bool) {
        guard isRunning, isPaused != paused else { return }
        isPaused = paused
        if paused {
            downloadDebounceTask?.cancel()
            downloadDebounceTask = nil
            downloadScanPending = false
            stopDownloadPolling()
            stopBuildPolling()
        } else {
            scanDownloadsNow()
            scheduleBuildPolling(immediateScan: true)
        }
    }

    private func registerPowerObserver() {
        unregisterPowerObserver()
        powerStateObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning, !self.isPaused else { return }
                self.scheduleBuildPolling(immediateScan: false)
            }
        }
    }

    private func unregisterPowerObserver() {
        if let powerStateObserver {
            NotificationCenter.default.removeObserver(powerStateObserver)
            self.powerStateObserver = nil
        }
    }

    // MARK: - External Task Registration (e.g., Quick Drop MediaConverter)

    func upsertExternalTask(
        id: String,
        kind: NotchProgressTaskKind,
        title: String,
        progress: Double?,
        detail: String,
        outputURL: URL? = nil
    ) {
        let existingStart = externalTasks[id]?.startedAt ?? Date()
        externalTasks[id] = NotchProgressTask(
            id: id,
            kind: kind,
            title: title,
            progress: progress,
            detail: detail,
            startedAt: existingStart,
            outputURL: outputURL
        )
        rebuildActiveTasks()
    }

    func completeExternalTask(
        id: String,
        title: String,
        detail: String,
        kind: NotchProgressTaskKind,
        outputURL: URL? = nil
    ) {
        externalTasks.removeValue(forKey: id)
        rebuildActiveTasks()
        LiveActivityCenter.shared.taskDidComplete(
            title: title,
            detail: detail,
            kind: kind,
            fileURL: outputURL
        )
    }

    func removeExternalTask(id: String) {
        externalTasks.removeValue(forKey: id)
        rebuildActiveTasks()
    }

    // MARK: - ~/Downloads FSEvent Watcher

    /// Creates a `DispatchSourceFileSystemObject` strictly in a `nonisolated` context so that
    /// Swift 6 never binds `@MainActor` isolation checks (`_swift_task_checkIsolatedSwift`) to
    /// the event or cancel handlers invoked on `queue`.
    nonisolated static func makeDirectoryWatcher(
        directoryURL: URL,
        queue: DispatchQueue,
        onEvent: @escaping @Sendable () -> Void
    ) -> (any DispatchSourceFileSystemObject)? {
        let fd = open(directoryURL.path, O_EVTONLY)
        guard fd >= 0 else { return nil }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete],
            queue: queue
        )
        source.setEventHandler {
            onEvent()
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        return source
    }

    private func startDownloadsWatcher() {
        guard downloadsSource == nil else { return }
        let downloadsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        downloadsSource = Self.makeDirectoryWatcher(directoryURL: downloadsURL, queue: queue) { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedDownloadScan()
            }
        }
    }

    private func stopDownloadsWatcher() {
        downloadsSource?.cancel()
        downloadsSource = nil
    }

    private func scheduleDebouncedDownloadScan() {
        guard isRunning, !isPaused else { return }
        downloadDebounceTask?.cancel()
        downloadDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let self, !Task.isCancelled, self.isRunning, !self.isPaused else { return }
            self.scanDownloadsNow()
        }
    }

    private func scanDownloadsNow() {
        guard isRunning, !isPaused else { return }
        if downloadScanInFlight {
            downloadScanPending = true
            return
        }
        downloadScanInFlight = true
        let downloadsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        queue.async { [weak self] in
            let snapshots = Self.scanDownloadsDirectory(at: downloadsURL)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.downloadScanInFlight = false
                if self.isRunning && !self.isPaused {
                    self.applyDownloadSnapshots(snapshots)
                }
                if self.downloadScanPending && self.isRunning && !self.isPaused {
                    self.downloadScanPending = false
                    self.scanDownloadsNow()
                }
            }
        }
    }

    func applyDownloadSnapshots(_ snapshots: [ActiveDownloadSnapshot], now: Date = Date()) {
        guard isRunning || AppInfo.isRunningTests else { return }
        let newByPath = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.filePath, $0) })

        // Detect completed downloads: previously tracked partial file disappeared and final file exists
        for (oldPath, oldSnap) in trackedDownloads where newByPath[oldPath] == nil {
            downloadFirstSeen.removeValue(forKey: oldPath)
            if FileManager.default.fileExists(atPath: oldSnap.finalURL.path) {
                let finalSize = (try? FileManager.default.attributesOfItem(atPath: oldSnap.finalURL.path)[.size] as? Int64) ?? oldSnap.bytesDownloaded
                let sizeText = ByteCountFormatter.string(fromByteCount: max(0, finalSize), countStyle: .file)
                LiveActivityCenter.shared.taskDidComplete(
                    title: oldSnap.title,
                    detail: "\(localized("Download complete")) • \(sizeText)",
                    kind: .download,
                    fileURL: oldSnap.finalURL
                )
            }
        }

        for path in newByPath.keys where downloadFirstSeen[path] == nil {
            downloadFirstSeen[path] = now
        }

        trackedDownloads = newByPath
        if isRunning {
            if !trackedDownloads.isEmpty && !isPaused {
                ensureDownloadPolling()
            } else {
                stopDownloadPolling()
            }
        }
        rebuildActiveTasks(now: now)
    }

    private func ensureDownloadPolling() {
        guard downloadPollTimer == nil else { return }
        let interval: TimeInterval = ProcessInfo.processInfo.isLowPowerModeEnabled ? 2.5 : 1.5
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scanDownloadsNow()
            }
        }
        timer.tolerance = interval * 0.25
        RunLoop.main.add(timer, forMode: .common)
        downloadPollTimer = timer
    }

    private func stopDownloadPolling() {
        downloadPollTimer?.invalidate()
        downloadPollTimer = nil
    }

    // MARK: - Long Builds Monitoring (Kernel-direct via libproc)

    private func scheduleBuildPolling(immediateScan: Bool) {
        let hasActiveOrPending = !buildFirstSeen.isEmpty || !promotedBuilds.isEmpty
        let interval = Self.recommendedBuildPollInterval(
            hasActiveOrPendingBuild: hasActiveOrPending,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
        if let timer = buildPollTimer, timer.isValid, abs(currentBuildPollInterval - interval) < 0.05 {
            if immediateScan { scanBuildsNow() }
            return
        }
        stopBuildPolling()
        currentBuildPollInterval = interval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scanBuildsNow()
            }
        }
        timer.tolerance = interval * 0.25
        RunLoop.main.add(timer, forMode: .common)
        buildPollTimer = timer
        if immediateScan {
            scanBuildsNow()
        }
    }

    private func stopBuildPolling() {
        buildPollTimer?.invalidate()
        buildPollTimer = nil
        currentBuildPollInterval = 0
    }

    private func scanBuildsNow() {
        guard isRunning, !isPaused, !buildScanInFlight else { return }
        buildScanInFlight = true
        queue.async { [weak self] in
            let detected = Self.detectActiveBuildGroups()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.buildScanInFlight = false
                guard self.isRunning, !self.isPaused else { return }
                self.applyDetectedBuilds(detected)
            }
        }
    }

    func applyDetectedBuilds(_ activeGroups: Set<String>, now: Date = Date()) {
        guard isRunning || AppInfo.isRunningTests else { return }

        // Track new build groups and promote those alive >= minimumBuildDuration
        for group in activeGroups {
            if let first = buildFirstSeen[group] {
                if promotedBuilds[group] == nil && now.timeIntervalSince(first) >= Self.minimumBuildDuration {
                    promotedBuilds[group] = first
                }
            } else {
                buildFirstSeen[group] = now
            }
        }

        // Detect finished builds
        for (group, startedAt) in promotedBuilds where !activeGroups.contains(group) {
            let elapsed = max(1, Int(now.timeIntervalSince(startedAt)))
            let formatted = Self.formatDuration(elapsed)
            LiveActivityCenter.shared.taskDidComplete(
                title: group,
                detail: "\(localized("Build finished")) • \(formatted)",
                kind: .build,
                fileURL: nil
            )
            promotedBuilds.removeValue(forKey: group)
        }

        for group in Array(buildFirstSeen.keys) where !activeGroups.contains(group) {
            buildFirstSeen.removeValue(forKey: group)
        }

        if isRunning && !isPaused {
            scheduleBuildPolling(immediateScan: false)
        }
        rebuildActiveTasks(now: now)
    }

    private func rebuildActiveTasks(now: Date = Date()) {
        var result: [NotchProgressTask] = []

        // 1. Conversions first (immediate user action)
        result.append(contentsOf: externalTasks.values.sorted { $0.startedAt < $1.startedAt })

        // 2. Active downloads
        for snap in trackedDownloads.values.sorted(by: { $0.title < $1.title }) {
            let sizeStr = ByteCountFormatter.string(fromByteCount: max(0, snap.bytesDownloaded), countStyle: .file)
            let detail = snap.progress.map { "\(Int(($0 * 100).rounded()))%" } ?? sizeStr
            result.append(NotchProgressTask(
                id: "dl:\(snap.filePath)",
                kind: .download,
                title: snap.title,
                progress: snap.progress,
                detail: detail,
                startedAt: downloadFirstSeen[snap.filePath] ?? now,
                outputURL: snap.finalURL
            ))
        }

        // 3. Long builds
        for (group, startedAt) in promotedBuilds.sorted(by: { $0.value < $1.value }) {
            let elapsed = max(1, Int(now.timeIntervalSince(startedAt)))
            result.append(NotchProgressTask(
                id: "build:\(group)",
                kind: .build,
                title: group,
                progress: nil,
                detail: Self.formatDuration(elapsed),
                startedAt: startedAt,
                outputURL: nil
            ))
        }

        if result != activeTasks {
            activeTasks = result
        }
    }

    // MARK: - Pure Static Helpers (Testable & Nonisolated)

    nonisolated static func scanDownloadsDirectory(at directory: URL) -> [ActiveDownloadSnapshot] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var results: [ActiveDownloadSnapshot] = []
        for url in entries {
            let ext = url.pathExtension.lowercased()
            guard ext == "crdownload" || ext == "download" || ext == "part" else { continue }

            let finalURL = url.deletingPathExtension()
            let title = finalURL.lastPathComponent
            var bytes: Int64 = 0
            var totalBytes: Int64? = nil

            if ext == "download" {
                // Safari .download bundle often contains Info.plist with exact progress counters
                let plistURL = url.appendingPathComponent("Info.plist")
                if let dict = NSDictionary(contentsOf: plistURL) {
                    if let soFar = dict["DownloadEntryProgressBytesSoFar"] as? NSNumber {
                        bytes = soFar.int64Value
                    }
                    if let total = dict["DownloadEntryProgressTotalToLoad"] as? NSNumber, total.int64Value > 0 {
                        totalBytes = total.int64Value
                    }
                }
                if bytes == 0 {
                    bytes = directoryOrFileSize(at: url)
                }
            } else {
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
                if values?.isDirectory == true {
                    bytes = directoryOrFileSize(at: url)
                } else if let fileSize = values?.fileSize {
                    bytes = Int64(fileSize)
                } else {
                    bytes = directoryOrFileSize(at: url)
                }
            }

            results.append(ActiveDownloadSnapshot(
                filePath: url.path,
                finalURL: finalURL,
                title: title.isEmpty ? url.lastPathComponent : title,
                bytesDownloaded: bytes,
                totalBytes: totalBytes
            ))
        }
        return results
    }

    nonisolated private static func directoryOrFileSize(at url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            return (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        }
        var total: Int64 = 0
        if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let fileURL as URL in enumerator {
                if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                    total += Int64(size)
                }
            }
        }
        return total
    }

    nonisolated static func matchBuildGroup(forProcessName rawName: String) -> String? {
        let name = rawName.lowercased()
        if name == "xcodebuild" || name == "ibtool" || name == "actool" {
            return "Xcode Build"
        }
        if name == "swift-frontend" || name == "swift-build" || name == "swift-package" || name == "swiftc" {
            return "Swift Build"
        }
        if name == "cargo" || name == "rustc" {
            return "Cargo Build"
        }
        return nil
    }

    /// Fast-path matcher operating directly on `proc_name`'s C buffer to avoid allocating
    /// hundreds of Swift `String` / `[UInt8]` buffers for unrelated processes on every tick.
    nonisolated private static func matchBuildGroupFast(_ buffer: [CChar], length: Int) -> String? {
        // Shortest known build tool is "cargo"/"rustc" (5 bytes); longest is "swift-frontend" (14 bytes)
        guard length >= 5 && length <= 14 else { return nil }
        let first = UInt8(bitPattern: buffer[0]) | 0x20
        // Only decode to String if first ASCII letter matches x, i, a, s, c, or r
        switch first {
        case UInt8(ascii: "x"), UInt8(ascii: "i"), UInt8(ascii: "a"),
             UInt8(ascii: "s"), UInt8(ascii: "c"), UInt8(ascii: "r"):
            let procName = buffer.withUnsafeBufferPointer { ptr -> String in
                let bytes = UnsafeRawBufferPointer(start: ptr.baseAddress, count: length)
                return String(decoding: bytes, as: UTF8.self)
            }
            return matchBuildGroup(forProcessName: procName)
        default:
            return nil
        }
    }

    nonisolated static func detectActiveBuildGroups() -> Set<String> {
        let count = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard count > 0 else { return [] }

        let capacity = Int(count) / MemoryLayout<pid_t>.stride + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let bytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, Int32(capacity * MemoryLayout<pid_t>.stride))
        guard bytes > 0 else { return [] }

        let actualCount = Int(bytes) / MemoryLayout<pid_t>.stride
        var groups: Set<String> = []
        var nameBuffer = [CChar](repeating: 0, count: Int(MAXCOMLEN) + 1)

        for i in 0..<actualCount {
            let pid = pids[i]
            guard pid > 0 else { continue }
            let len = proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))
            guard len > 0 else { continue }
            if let group = matchBuildGroupFast(nameBuffer, length: Int(len)) {
                groups.insert(group)
                // Early exit once all 3 build groups have been seen
                if groups.count == 3 { break }
            }
        }
        return groups
    }

    nonisolated static func formatDuration(_ totalSeconds: Int) -> String {
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
