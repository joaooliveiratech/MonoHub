import Darwin
import Foundation

nonisolated struct VolumeStats: Sendable {
    let totalBytes: Int64
    let freeBytes: Int64
    let availableBytes: Int64
    let usedBytes: Int64
    let purgeableBytes: Int64

    init(
        totalBytes: Int64,
        freeBytes: Int64,
        availableBytes: Int64,
        usedBytes: Int64,
        purgeableBytes: Int64 = 0
    ) {
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
        self.availableBytes = availableBytes
        self.usedBytes = usedBytes
        self.purgeableBytes = purgeableBytes
    }

    var usedPercentage: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }

    var formattedTotal: String { Formatting.bytes(totalBytes) }
    var formattedUsed: String { Formatting.bytes(usedBytes) }
    var formattedFree: String { Formatting.bytes(freeBytes) }
    var formattedAvailable: String { Formatting.bytes(availableBytes) }
    var formattedPurgeable: String { Formatting.bytes(purgeableBytes) }
    var formattedPercentage: String { Formatting.percentage(usedPercentage) }
}

nonisolated struct DiskFolderEntry: Identifiable, Sendable, Equatable {
    let id: UUID
    let name: String
    let url: URL
    let size: Int64
    let isDirectory: Bool
    let icon: String

    var formattedSize: String { Formatting.bytes(size) }
    var isAppBundle: Bool { url.pathExtension.lowercased() == "app" }

    func makeAppItem(running: [RunningAppSnapshot]) -> AppItem? {
        guard isAppBundle else { return nil }
        let standardized = url.standardizedFileURL
        let resolved = standardized.resolvingSymlinksInPath()
        let info = Bundle(url: standardized)?.infoDictionary
        let identifier = (info?["CFBundleIdentifier"] as? String) ?? ""
        let appName = (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? standardized.deletingPathExtension().lastPathComponent
        let version = (info?["CFBundleShortVersionString"] as? String)
            ?? (info?["CFBundleVersion"] as? String)
            ?? "—"
        let runningIds = Set(running.map(\.bundleIdentifier).filter { !$0.isEmpty })
        let runningPaths = Set(running.map(\.bundlePath).filter { !$0.isEmpty })
        return AppItem(
            name: appName,
            bundleIdentifier: identifier,
            bundleURL: standardized,
            version: version,
            isSystemApp: AppScanner.isSystemAppBundle(at: standardized),
            isRunning: runningPaths.contains(standardized.path)
                || runningPaths.contains(resolved.path)
                || (!identifier.isEmpty && runningIds.contains(identifier))
        )
    }

    init(
        id: UUID = UUID(),
        name: String,
        url: URL,
        size: Int64,
        isDirectory: Bool = true,
        icon: String = "folder.fill"
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.size = size
        self.isDirectory = isDirectory
        self.icon = icon
    }
}

nonisolated final class DiskAnalyzerEngine: Sendable {
    static let shared = DiskAnalyzerEngine()

    static let defaultThresholdBytes: Int64 = 104_857_600

    private init() {}

    func getVolumeStats(for path: String = "/") -> VolumeStats {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]
        if let values = try? url.resourceValues(forKeys: keys),
           let total = values.volumeTotalCapacity, total > 0 {
            let total64 = Int64(total)
            let free64 = Int64(values.volumeAvailableCapacity ?? 0)
            let important64 = values.volumeAvailableCapacityForImportantUsage ?? free64
            let available64 = max(free64, important64)
            let purgeable64 = max(0, available64 - free64)
            let used64 = max(0, total64 - available64)
            return VolumeStats(
                totalBytes: total64,
                freeBytes: available64,
                availableBytes: available64,
                usedBytes: used64,
                purgeableBytes: purgeable64
            )
        }

        var stat = statfs()
        guard statfs(path, &stat) == 0 else {
            return VolumeStats(totalBytes: 0, freeBytes: 0, availableBytes: 0, usedBytes: 0)
        }

        let blockSize = Int64(stat.f_bsize)
        let total = Int64(stat.f_blocks) * blockSize
        let free = Int64(stat.f_bfree) * blockSize
        let available = Int64(stat.f_bavail) * blockSize

        return VolumeStats(
            totalBytes: total,
            freeBytes: free,
            availableBytes: available,
            usedBytes: max(0, total - free)
        )
    }

    static var scanDirectories: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ["Downloads", "Documents", "Desktop", "Movies", "Music", "Pictures"].map {
            home.appendingPathComponent($0, isDirectory: true)
        }
    }

    static var topLevelBreakdownDirectories: [(name: String, url: URL, icon: String)] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let fm = FileManager.default
        var candidates: [(String, URL, String)] = [
            ("Applications", URL(fileURLWithPath: "/Applications", isDirectory: true), "app.badge"),
            ("Library", home.appendingPathComponent("Library", isDirectory: true), "books.vertical"),
            ("Downloads", home.appendingPathComponent("Downloads", isDirectory: true), "arrow.down.circle"),
            ("Documents", home.appendingPathComponent("Documents", isDirectory: true), "doc.text"),
            ("Desktop", home.appendingPathComponent("Desktop", isDirectory: true), "menubar.dock.rectangle"),
            ("Movies", home.appendingPathComponent("Movies", isDirectory: true), "film"),
            ("Music", home.appendingPathComponent("Music", isDirectory: true), "music.note"),
            ("Pictures", home.appendingPathComponent("Pictures", isDirectory: true), "photo")
        ]
        for devName in ["dev", "Developer", "Projects", "Code"] {
            let devURL = home.appendingPathComponent(devName, isDirectory: true)
            if fm.fileExists(atPath: devURL.path) {
                candidates.append((devName, devURL, "chevron.left.forwardslash.chevron.right"))
            }
        }
        return candidates.filter { fm.fileExists(atPath: $0.1.path) }
    }

    static var removableBreakdownRoots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let names = ["Downloads", "Documents", "Desktop", "Movies", "Music", "Pictures", "dev", "Developer", "Projects", "Code"]
        return names.map { home.appendingPathComponent($0, isDirectory: true) }
    }

    func canUninstallApp(_ entry: DiskFolderEntry) -> Bool {
        guard entry.isAppBundle else { return false }
        let standardized = entry.url.standardizedFileURL
        guard !AppScanner.isSystemAppBundle(at: standardized) else { return false }
        let info = Bundle(url: standardized)?.infoDictionary
        let identifier = (info?["CFBundleIdentifier"] as? String) ?? ""
        if identifier.lowercased().hasPrefix("com.apple.") || identifier == Bundle.main.bundleIdentifier {
            return false
        }
        return !WhitelistManager.shared.isWhitelisted(path: standardized.path)
    }

    func canRemoveDirectly(_ entry: DiskFolderEntry) -> Bool {
        guard !entry.isAppBundle else { return false }
        guard SafeFileRemover.validate(entry.url, allowedRoots: Self.removableBreakdownRoots) == nil else {
            return false
        }
        return PathSafety.isAccessibleAndDeletable(entry.url)
    }

    func removeBreakdownEntry(_ entry: DiskFolderEntry, options: CleanupOptions) async -> RemovalReport {
        let target = RemovalTarget(
            url: entry.url,
            displayName: entry.name,
            size: entry.size,
            allowedRoots: Self.removableBreakdownRoots
        )
        return await CleanupExecutor.execute(
            [target],
            options: options,
            action: localized("Disk Analysis Removal"),
            details: { report in localized("Removed %d items from Disk Analysis", report.removedURLs.count) }
        )
    }

    @concurrent
    func scanFolderBreakdown(
        in directory: URL? = nil,
        progress: ProgressReporter = .silent
    ) async -> [DiskFolderEntry] {
        let fm = FileManager.default
        struct PendingEntry: Sendable {
            let name: String
            let url: URL
            let isDirectory: Bool
            let icon: String
        }

        var pending: [PendingEntry] = []
        if let directory {
            progress.report(ScanProgress(message: localized("Analyzing %@…", directory.lastPathComponent)), force: true)
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
            guard let contents = try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            ) else { return [] }

            for child in contents {
                if Task.isCancelled { return [] }
                let values = try? child.resourceValues(forKeys: keys)
                if values?.isSymbolicLink == true { continue }
                let isDir = values?.isDirectory == true
                let isPackage = values?.isPackage == true
                let icon: String
                if isPackage {
                    icon = "shippingbox"
                } else if isDir {
                    icon = "folder.fill"
                } else {
                    icon = LargeFileType.detect(for: child).systemIcon
                }
                pending.append(PendingEntry(
                    name: child.lastPathComponent,
                    url: child.standardizedFileURL,
                    isDirectory: isDir && !isPackage,
                    icon: icon
                ))
            }
        } else {
            progress.report(ScanProgress(message: localized("Analyzing disk folders…")), force: true)
            for item in Self.topLevelBreakdownDirectories {
                pending.append(PendingEntry(
                    name: item.name,
                    url: item.url.standardizedFileURL,
                    isDirectory: true,
                    icon: item.icon
                ))
            }
        }

        guard !pending.isEmpty else { return [] }
        let total = pending.count
        let sizes = await DirectorySize.allocatedSizes(of: pending.map(\.url)) { done in
            progress.report(ScanProgress(message: localized("Calculating sizes…"), completed: done, total: total))
        }
        if Task.isCancelled { return [] }

        return pending.compactMap { entry in
            let size = sizes[entry.url] ?? 0
            guard size > 0 else { return nil }
            return DiskFolderEntry(
                name: entry.name,
                url: entry.url,
                size: size,
                isDirectory: entry.isDirectory,
                icon: entry.icon
            )
        }
        .sorted { $0.size > $1.size }
    }

    private static let resourceKeys: Set<URLResourceKey> = [
        .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .totalFileAllocatedSizeKey, .contentModificationDateKey
    ]

    @concurrent
    func scanLargeFiles(thresholdBytes: Int64 = DiskAnalyzerEngine.defaultThresholdBytes, progress: ProgressReporter = .silent) async -> [LargeFileItem] {
        let fileManager = FileManager.default
        let whitelist = WhitelistManager.shared
        var largeFiles: [LargeFileItem] = []
        var visited = 0

        for directory in Self.scanDirectories {
            guard fileManager.fileExists(atPath: directory.path),
                  !whitelist.isUserWhitelisted(path: directory.path),
                  let enumerator = fileManager.enumerator(
                    at: directory,
                    includingPropertiesForKeys: Array(Self.resourceKeys),
                    options: [.skipsPackageDescendants, .skipsHiddenFiles],
                    errorHandler: { _, _ in true }
                  ) else { continue }

            while let fileURL = enumerator.nextObject() as? URL {
                visited += 1
                if visited & 511 == 0 {
                    if Task.isCancelled { return [] }
                    progress.report(ScanProgress(message: localized("Analyzing %@…", directory.lastPathComponent), completed: visited))
                }
                guard let values = try? fileURL.resourceValues(forKeys: Self.resourceKeys) else { continue }
                if values.isDirectory == true {
                    let name = fileURL.lastPathComponent
                    if name == "node_modules" || name == "Pods" || name == "DerivedData" || ProjectPurgeEngine.isArtifact(named: name, in: fileURL.deletingLastPathComponent()) {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                guard values.isRegularFile == true,
                      values.isSymbolicLink != true,
                      fileURL.pathExtension.lowercased() != "icloud" else { continue }
                let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                guard size >= thresholdBytes, !whitelist.blocksRemoval(of: fileURL.path) else { continue }
                largeFiles.append(LargeFileItem(
                    name: fileURL.lastPathComponent,
                    url: fileURL.standardizedFileURL,
                    size: size,
                    fileType: LargeFileType.detect(for: fileURL),
                    lastModified: values.contentModificationDate ?? Date()
                ))
            }
        }

        return largeFiles.sorted { $0.size > $1.size }
    }

    func remove(files: [LargeFileItem], options: CleanupOptions) async -> RemovalReport {
        let roots = Self.scanDirectories
        let targets = files.map {
            RemovalTarget(url: $0.url, displayName: $0.name, size: $0.size, allowedRoots: roots)
        }
        return await CleanupExecutor.execute(
            targets,
            options: options,
            action: localized("Large File Deletion"),
            details: { report in localized("Removed %d large files", report.removedURLs.count) }
        )
    }
}
