import AppKit
import Foundation
import Observation

@Observable
@MainActor
final class WallpaperEngine {
    static let shared = WallpaperEngine()
    static let noneWallpaperID = "__none__"

    private let store: WallpaperLibraryStore
    private let windowController = WallpaperWindowController()
    private let pauseMonitor = SmartPauseMonitor()
    private var screenObserver: (any NSObjectProtocol)?

    // Tracked async tasks so stop() cancels 100% of background work
    private var offlineScanTask: Task<Void, Never>?
    private var catalogFetchTask: Task<Void, Never>?
    private var cacheSizeTask: Task<Void, Never>?
    private var downloadTasks: [String: Task<Void, Never>] = [:]
    private var optimizeTasks: [String: Task<Void, Never>] = [:]
    private var persistTask: Task<Void, Never>?
    private var isLoadingPersistedState = false

    private(set) var isRunning = false
    private(set) var connectedDisplays: [ConnectedDisplayInfo] = []
    private(set) var displayDecisions: [String: DisplayPlaybackDecision] = [:]
    private(set) var powerSnapshot = PowerEnvironmentSnapshot()
    private(set) var cachedDiskUsageBytes: Int64 = 0
    private(set) var sourcesWithAPIKey: Set<String> = []

    /// Active target display for one-click Apply actions (`nil` = All Displays).
    var selectedTargetDisplayID: String?

    var libraryItems: [WallpaperItem] = []
    var sources: [WallpaperSource] = WallpaperSource.defaultSources
    var displayAssignments: [String: String] = [:]
    var defaultWallpaperID: String? = "shader-liquidAurora"
    var watchedFolderPath: String?
    var tabOrder: [LiveWallpaperSubTab] = LiveWallpaperSubTab.allCases
    var hiddenWallpaperIDs: Set<String> = []
    private var deletedBuiltInSourceIDs: Set<String> = []

    var metalShadersEnabled: Bool = true {
        didSet {
            guard !isLoadingPersistedState, metalShadersEnabled != oldValue else { return }
            if !metalShadersEnabled {
                if let def = defaultWallpaperID, def.hasPrefix("shader-") {
                    defaultWallpaperID = libraryItems.first?.id ?? Self.noneWallpaperID
                }
                for (displayID, assignedID) in displayAssignments where assignedID.hasPrefix("shader-") {
                    displayAssignments[displayID] = Self.noneWallpaperID
                }
            }
            persist()
            reevaluateAndSync()
        }
    }

    var shaderConfig: MetalShaderConfig = .default {
        didSet {
            guard !isLoadingPersistedState, shaderConfig != oldValue else { return }
            persist()
            syncWindows()
        }
    }

    var powerPolicy: WallpaperPowerPolicy = .default {
        didSet {
            guard !isLoadingPersistedState, powerPolicy != oldValue else { return }
            pauseMonitor.updateOcclusionConfig(
                enabled: powerPolicy.pauseWhenOccluded,
                threshold: powerPolicy.occlusionCoverageThreshold
            )
            persist()
            reevaluateAndSync()
        }
    }

    var isManuallyPaused = false {
        didSet {
            pauseMonitor.setUserPaused(isManuallyPaused)
        }
    }

    // Online catalog state (strictly user-triggered)
    var catalogItems: [CatalogWallpaperItem] = []
    var isFetchingCatalog = false
    var catalogErrorMessage: String?
    var activeDownloadIDs: Set<String> = []
    var optimizingItemIDs: Set<String> = []
    var statusBannerMessage: String?

    init(store: WallpaperLibraryStore = WallpaperLibraryStore()) {
        self.store = store
        loadPersistedState()
    }

    var shaderItems: [WallpaperItem] {
        guard metalShadersEnabled else { return [] }
        return MetalShaderPresetID.allCases.map { $0.toWallpaperItem() }
    }

    var allSelectableWallpapers: [WallpaperItem] {
        shaderItems + libraryItems
    }

    func wallpaper(for id: String?) -> WallpaperItem? {
        guard let id, id != Self.noneWallpaperID else { return nil }
        return allSelectableWallpapers.first { $0.id == id }
    }

    func start() {
        guard !isRunning, LiveWallpaperGate.isOpen else { return }
        isRunning = true

        refreshConnectedDisplays()
        scanOfflineSources()
        refreshCacheSize()
        refreshAPIKeyStatus()

        pauseMonitor.onSnapshotChanged = { [weak self] snapshot in
            guard let self, self.isRunning, LiveWallpaperGate.isOpen else { return }
            self.powerSnapshot = snapshot
            self.reevaluateAndSync()
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning, LiveWallpaperGate.isOpen else { return }
                self.refreshConnectedDisplays()
                self.reevaluateAndSync()
            }
        }

        syncPauseMonitorDemand()
        reevaluateAndSync()
    }

    func stop() {
        isRunning = false

        // 1. Cancel every in-flight background task
        offlineScanTask?.cancel()
        offlineScanTask = nil

        catalogFetchTask?.cancel()
        catalogFetchTask = nil
        isFetchingCatalog = false

        cacheSizeTask?.cancel()
        cacheSizeTask = nil

        for (_, task) in downloadTasks { task.cancel() }
        downloadTasks.removeAll()
        activeDownloadIDs.removeAll()

        for (_, task) in optimizeTasks { task.cancel() }
        optimizeTasks.removeAll()
        optimizingItemIDs.removeAll()

        if persistTask != nil {
            persistTask?.cancel()
            persistTask = nil
            store.saveState(currentPersistedState())
        }

        // 2. Stop monitors, timers, and observers
        pauseMonitor.stop()
        pauseMonitor.onSnapshotChanged = nil

        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }

        // 3. Destroy all desktop windows, AVPlayers, and Metal views
        windowController.teardownAll()
        displayDecisions.removeAll()
        WallpaperThumbnailService.clearMemoryCache()
    }

    func refreshConnectedDisplays() {
        let displays = WallpaperWindowController.connectedDisplays()
        if displays != connectedDisplays {
            connectedDisplays = displays
        }
        if let target = selectedTargetDisplayID,
           !displays.contains(where: { $0.id == target }) {
            selectedTargetDisplayID = nil
        }
    }

    func effectiveWallpaperID(for displayID: String) -> String {
        displayAssignments[displayID] ?? defaultWallpaperID ?? Self.noneWallpaperID
    }

    func displaysUsingWallpaper(_ itemID: String) -> [ConnectedDisplayInfo] {
        connectedDisplays.filter { effectiveWallpaperID(for: $0.id) == itemID }
    }

    func isWallpaperActive(_ itemID: String, on displayID: String? = nil) -> Bool {
        if let displayID {
            return effectiveWallpaperID(for: displayID) == itemID
        }
        if connectedDisplays.isEmpty {
            return defaultWallpaperID == itemID || displayAssignments.values.contains(itemID)
        }
        return connectedDisplays.contains { effectiveWallpaperID(for: $0.id) == itemID }
    }

    func hasAPIKey(forSourceID sourceID: String) -> Bool {
        sourcesWithAPIKey.contains(sourceID)
    }

    func refreshAPIKeyStatus() {
        var ready = Set<String>()
        for source in sources where source.kind.supportsAPIKey {
            if WallpaperKeychainStore.hasAPIKey(forSourceID: source.id) {
                ready.insert(source.id)
            }
        }
        sourcesWithAPIKey = ready
    }

    func refreshCacheSize() {
        cacheSizeTask?.cancel()
        let storeRef = store
        cacheSizeTask = Task.detached(priority: .utility) {
            let bytes = storeRef.totalCacheSizeBytes()
            if Task.isCancelled { return }
            await MainActor.run {
                self.cachedDiskUsageBytes = bytes
            }
        }
    }

    func assignWallpaper(_ item: WallpaperItem, toDisplayID displayID: String?) {
        if item.kind == .metalShader && !metalShadersEnabled {
            metalShadersEnabled = true
        }
        if let displayID {
            displayAssignments[displayID] = item.id
        } else {
            defaultWallpaperID = item.id
            displayAssignments.removeAll()
        }
        persist()
        reevaluateAndSync()
    }

    func clearWallpaper(forDisplayID displayID: String?) {
        if let displayID {
            displayAssignments[displayID] = Self.noneWallpaperID
        } else {
            defaultWallpaperID = Self.noneWallpaperID
            displayAssignments.removeAll()
        }
        persist()
        reevaluateAndSync()
    }

    func toggleManualPause() {
        isManuallyPaused.toggle()
    }

    // MARK: - Hide / Unhide Wallpapers

    func isHidden(_ id: String) -> Bool {
        hiddenWallpaperIDs.contains(id)
    }

    func toggleHidden(_ id: String) {
        if hiddenWallpaperIDs.contains(id) {
            hiddenWallpaperIDs.remove(id)
        } else {
            hiddenWallpaperIDs.insert(id)
        }
        persist()
    }

    func unhideAll() {
        hiddenWallpaperIDs.removeAll()
        persist()
    }

    // MARK: - Tab Ordering

    func moveTab(_ moving: LiveWallpaperSubTab, before target: LiveWallpaperSubTab) {
        guard moving != target,
              let fromIdx = tabOrder.firstIndex(of: moving),
              let toIdx = tabOrder.firstIndex(of: target) else { return }
        var updated = tabOrder
        let item = updated.remove(at: fromIdx)
        updated.insert(item, at: toIdx)
        tabOrder = updated
        persist()
    }

    func moveTab(_ tab: LiveWallpaperSubTab, offset: Int) {
        guard let idx = tabOrder.firstIndex(of: tab) else { return }
        let destination = idx + offset
        guard tabOrder.indices.contains(destination) else { return }
        var updated = tabOrder
        updated.swapAt(idx, destination)
        tabOrder = updated
        persist()
    }

    func resetTabOrder() {
        tabOrder = LiveWallpaperSubTab.allCases
        persist()
    }

    // MARK: - Local & Offline Library

    func scanOfflineSources() {
        guard isRunning, LiveWallpaperGate.isOpen else { return }
        offlineScanTask?.cancel()

        let localAerialSource = sources.first { $0.kind == .appleAerialLocal && $0.isEnabled }
        let aerialDir = localAerialSource?.endpointURL ?? "/Library/Application Support/com.apple.idleassetsd/Customer"
        let watchedPath = watchedFolderPath
        let storeRef = store

        offlineScanTask = Task.detached(priority: .utility) {
            if Task.isCancelled { return }
            let aerials = localAerialSource != nil ? storeRef.scanLocalAppleAerials(at: aerialDir) : []
            if Task.isCancelled { return }
            let folderItems: [WallpaperItem] = watchedPath.map {
                storeRef.scanFolder(at: URL(fileURLWithPath: $0, isDirectory: true))
            } ?? []
            if Task.isCancelled { return }

            await MainActor.run {
                guard self.isRunning, LiveWallpaperGate.isOpen else { return }
                self.mergeDiscoveredItems(aerials + folderItems)
            }
        }
    }

    func importLocalFiles(_ urls: [URL]) {
        var addedCount = 0
        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard WallpaperLibraryStore.supportedVideoExtensions.contains(ext) else { continue }
            if libraryItems.contains(where: { $0.filePath == url.path }) { continue }
            let item = store.makeLocalVideoItem(from: url)
            libraryItems.insert(item, at: 0)
            addedCount += 1
        }
        if addedCount > 0 {
            persist()
            statusBannerMessage = String(format: localized("Imported %d video(s)"), addedCount)
        }
    }

    func setWatchedFolder(_ url: URL?) {
        watchedFolderPath = url?.path
        persist()
        scanOfflineSources()
    }

    func importFromDirectURL(_ rawURL: String, title: String) {
        guard isRunning, LiveWallpaperGate.isOpen else { return }
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let downloadKey = "manual-\(trimmed)"
        guard downloadTasks[downloadKey] == nil else { return }
        activeDownloadIDs.insert(downloadKey)
        catalogErrorMessage = nil

        downloadTasks[downloadKey] = Task {
            defer {
                activeDownloadIDs.remove(downloadKey)
                downloadTasks.removeValue(forKey: downloadKey)
            }
            do {
                let name = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Manual Wallpaper" : title
                let result = try await WallpaperCatalogService.downloadVideo(
                    from: trimmed,
                    suggestedName: name,
                    destinationDirectory: store.downloadsDirectory
                )
                guard !Task.isCancelled, isRunning, LiveWallpaperGate.isOpen else { return }
                let item = WallpaperItem(
                    title: name,
                    subtitle: localized("Downloaded manually"),
                    kind: .downloadedVideo,
                    category: "Downloads",
                    filePath: result.url.path,
                    remoteURL: trimmed,
                    fileSizeBytes: result.sizeBytes,
                    codecLabel: result.url.pathExtension.uppercased(),
                    isOptimizedForBattery: false
                )
                libraryItems.insert(item, at: 0)
                persist()
                refreshCacheSize()
                statusBannerMessage = localized("Wallpaper downloaded and added to library")
            } catch is CancellationError {
                return
            } catch {
                catalogErrorMessage = error.localizedDescription
            }
        }
    }

    func removeLibraryItem(_ item: WallpaperItem, moveFileToTrash: Bool) {
        libraryItems.removeAll { $0.id == item.id }
        if defaultWallpaperID == item.id {
            defaultWallpaperID = metalShadersEnabled ? "shader-liquidAurora" : (libraryItems.first?.id ?? Self.noneWallpaperID)
        }
        for (displayID, assignedID) in displayAssignments where assignedID == item.id {
            displayAssignments.removeValue(forKey: displayID)
        }
        if moveFileToTrash, let fileURL = item.fileURL, FileManager.default.fileExists(atPath: fileURL.path) {
            try? FileManager.default.trashItem(at: fileURL, resultingItemURL: nil)
            refreshCacheSize()
        }
        persist()
        reevaluateAndSync()
    }

    func optimizeItemForBattery(_ item: WallpaperItem, quality: WallpaperPreferredQuality = .hd1080) {
        guard isRunning, LiveWallpaperGate.isOpen, let sourceURL = item.fileURL, item.fileExists else { return }
        guard optimizeTasks[item.id] == nil else { return }
        optimizingItemIDs.insert(item.id)
        catalogErrorMessage = nil

        optimizeTasks[item.id] = Task {
            defer {
                optimizingItemIDs.remove(item.id)
                optimizeTasks.removeValue(forKey: item.id)
            }
            do {
                let result = try await WallpaperOptimizer.optimizeForBattery(
                    sourceURL: sourceURL,
                    destinationDirectory: store.optimizedDirectory,
                    maxResolution: quality
                )
                guard !Task.isCancelled, isRunning, LiveWallpaperGate.isOpen else { return }
                if let idx = libraryItems.firstIndex(where: { $0.id == item.id }) {
                    libraryItems[idx].filePath = result.outputURL.path
                    libraryItems[idx].fileSizeBytes = result.optimizedBytes
                    libraryItems[idx].resolutionLabel = result.resolutionLabel
                    libraryItems[idx].codecLabel = "HEVC"
                    libraryItems[idx].isOptimizedForBattery = true
                }
                persist()
                refreshCacheSize()
                reevaluateAndSync()
                statusBannerMessage = localized("Video optimized to HEVC for low battery usage")
            } catch is CancellationError {
                return
            } catch {
                catalogErrorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Online Catalog & Editable Sources

    func fetchCatalog(sourceID: String?, searchQuery: String) {
        guard isRunning, LiveWallpaperGate.isOpen else { return }
        catalogFetchTask?.cancel()
        isFetchingCatalog = true
        catalogErrorMessage = nil

        let targetSources: [WallpaperSource]
        if let sourceID, let single = sources.first(where: { $0.id == sourceID }) {
            targetSources = [single]
        } else {
            targetSources = sources.filter { $0.isEnabled && $0.kind.isOnline }
        }

        catalogFetchTask = Task {
            defer {
                isFetchingCatalog = false
                catalogFetchTask = nil
            }

            let indexedSources = Array(targetSources.enumerated())
            var resultsByIndex: [Int: [CatalogWallpaperItem]] = [:]
            var errorsByIndex: [Int: String] = [:]

            await withTaskGroup(of: (Int, Result<[CatalogWallpaperItem], any Error>).self) { group in
                for (index, source) in indexedSources {
                    let apiKey = WallpaperKeychainStore.loadAPIKey(forSourceID: source.id)
                    if source.requiresAPIKey && (apiKey?.isEmpty ?? true) {
                        continue
                    }
                    group.addTask {
                        do {
                            let items = try await WallpaperCatalogService.fetchItems(
                                from: source,
                                searchQuery: searchQuery,
                                apiKey: apiKey
                            )
                            return (index, .success(items))
                        } catch {
                            return (index, .failure(error))
                        }
                    }
                }

                for await (index, outcome) in group {
                    if Task.isCancelled { return }
                    switch outcome {
                    case .success(let items):
                        resultsByIndex[index] = items
                    case .failure(let error):
                        if !(error is CancellationError) {
                            let name = targetSources[index].name
                            errorsByIndex[index] = "\(name): \(error.localizedDescription)"
                        }
                    }
                }
            }

            guard !Task.isCancelled, isRunning, LiveWallpaperGate.isOpen else { return }
            let collected = indexedSources.flatMap { resultsByIndex[$0.offset] ?? [] }
            let errors = indexedSources.compactMap { errorsByIndex[$0.offset] }
            catalogItems = collected
            if collected.isEmpty && !errors.isEmpty {
                catalogErrorMessage = errors.joined(separator: "\n")
            }
        }
    }

    func downloadCatalogItem(
        _ catalogItem: CatalogWallpaperItem,
        applyImmediately: Bool = false,
        targetDisplayID: String? = nil
    ) {
        guard isRunning, LiveWallpaperGate.isOpen else { return }
        guard downloadTasks[catalogItem.id] == nil else { return }
        activeDownloadIDs.insert(catalogItem.id)
        catalogErrorMessage = nil

        downloadTasks[catalogItem.id] = Task {
            defer {
                activeDownloadIDs.remove(catalogItem.id)
                downloadTasks.removeValue(forKey: catalogItem.id)
            }
            do {
                let result = try await WallpaperCatalogService.downloadVideo(
                    from: catalogItem.videoURL,
                    suggestedName: catalogItem.title,
                    destinationDirectory: store.downloadsDirectory
                )
                guard !Task.isCancelled, isRunning, LiveWallpaperGate.isOpen else { return }
                let item = WallpaperItem(
                    title: catalogItem.title,
                    subtitle: catalogItem.sourceName,
                    kind: .downloadedVideo,
                    category: catalogItem.category,
                    filePath: result.url.path,
                    remoteURL: catalogItem.videoURL,
                    thumbnailURL: catalogItem.thumbnailURL,
                    sourceID: catalogItem.sourceID,
                    fileSizeBytes: result.sizeBytes,
                    resolutionLabel: catalogItem.resolutionLabel,
                    codecLabel: catalogItem.codecLabel,
                    isOptimizedForBattery: catalogItem.codecLabel?.uppercased() == "HEVC"
                )
                libraryItems.insert(item, at: 0)
                persist()
                refreshCacheSize()
                if applyImmediately {
                    assignWallpaper(item, toDisplayID: targetDisplayID)
                }
                statusBannerMessage = localized("Wallpaper downloaded and added to library")
            } catch is CancellationError {
                return
            } catch {
                catalogErrorMessage = error.localizedDescription
            }
        }
    }

    func upsertSource(_ source: WallpaperSource, apiKey: String?) {
        if let idx = sources.firstIndex(where: { $0.id == source.id }) {
            sources[idx] = source
        } else {
            sources.append(source)
        }
        if let apiKey {
            try? WallpaperKeychainStore.saveAPIKey(apiKey, forSourceID: source.id)
        }
        refreshAPIKeyStatus()
        persist()
        if source.kind == .appleAerialLocal {
            scanOfflineSources()
        }
    }

    func toggleSource(_ sourceID: String, enabled: Bool) {
        guard let idx = sources.firstIndex(where: { $0.id == sourceID }) else { return }
        sources[idx].isEnabled = enabled
        persist()
    }

    func deleteSource(_ source: WallpaperSource) {
        sources.removeAll { $0.id == source.id }
        if source.isBuiltIn {
            deletedBuiltInSourceIDs.insert(source.id)
        }
        WallpaperKeychainStore.deleteAPIKey(forSourceID: source.id)
        sourcesWithAPIKey.remove(source.id)
        catalogItems.removeAll { $0.sourceID == source.id }
        persist()
    }

    func resetBuiltInSources() {
        deletedBuiltInSourceIDs.removeAll()
        let customSources = sources.filter { !$0.isBuiltIn }
        sources = WallpaperSource.defaultSources + customSources
        refreshAPIKeyStatus()
        persist()
        scanOfflineSources()
    }

    func clearDownloadCache() {
        let fm = FileManager.default
        for dir in [store.downloadsDirectory, store.optimizedDirectory] {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for url in items {
                try? fm.trashItem(at: url, resultingItemURL: nil)
            }
        }
        libraryItems.removeAll { $0.kind == .downloadedVideo && !$0.fileExists }
        cachedDiskUsageBytes = 0
        persist()
        reevaluateAndSync()
    }

    // MARK: - Internal

    private func mergeDiscoveredItems(_ discovered: [WallpaperItem]) {
        var existingPaths = Set(libraryItems.compactMap(\.filePath))
        var changed = false
        for item in discovered {
            guard let path = item.filePath, !existingPaths.contains(path) else { continue }
            libraryItems.append(item)
            existingPaths.insert(path)
            changed = true
        }
        if changed {
            persist()
        }
    }

    private var hasAnyActiveWallpaper: Bool {
        if wallpaper(for: defaultWallpaperID) != nil {
            return true
        }
        return displayAssignments.values.contains { wallpaper(for: $0) != nil }
    }

    private func syncPauseMonitorDemand() {
        guard isRunning, LiveWallpaperGate.isOpen, hasAnyActiveWallpaper else {
            pauseMonitor.stop()
            return
        }
        pauseMonitor.start(
            coverageThreshold: powerPolicy.occlusionCoverageThreshold,
            occlusionEnabled: powerPolicy.pauseWhenOccluded
        )
    }

    private func reevaluateAndSync() {
        guard isRunning, LiveWallpaperGate.isOpen else {
            pauseMonitor.stop()
            windowController.teardownAll()
            return
        }
        syncPauseMonitorDemand()
        var decisions: [String: DisplayPlaybackDecision] = [:]
        for display in connectedDisplays {
            decisions[display.id] = WallpaperPowerEvaluator.evaluate(
                displayID: display.id,
                policy: powerPolicy,
                snapshot: powerSnapshot,
                baseShaderFPS: shaderConfig.fpsCap
            )
        }
        if decisions != displayDecisions {
            displayDecisions = decisions
        }
        syncWindows()
    }

    private func syncWindows() {
        guard isRunning, LiveWallpaperGate.isOpen else {
            windowController.teardownAll()
            return
        }
        var resolvedAssignments: [String: WallpaperItem] = [:]
        var clearedDisplayIDs: Set<String> = []
        for (displayID, wallpaperID) in displayAssignments {
            if wallpaperID == Self.noneWallpaperID {
                clearedDisplayIDs.insert(displayID)
            } else if let item = wallpaper(for: wallpaperID) {
                resolvedAssignments[displayID] = item
            }
        }
        let fallback = wallpaper(for: defaultWallpaperID)
        windowController.sync(
            assignments: resolvedAssignments,
            clearedDisplayIDs: clearedDisplayIDs,
            fallbackItem: fallback,
            metalShadersEnabled: metalShadersEnabled,
            scalingMode: powerPolicy.videoScalingMode,
            shaderConfig: shaderConfig,
            decisions: displayDecisions
        )
    }

    private func loadPersistedState() {
        isLoadingPersistedState = true
        defer { isLoadingPersistedState = false }

        let state = store.loadState()
        self.libraryItems = state.items.filter { $0.fileExists || $0.kind == .metalShader }
        self.deletedBuiltInSourceIDs = state.deletedBuiltInSourceIDs
        self.hiddenWallpaperIDs = state.hiddenWallpaperIDs

        // Remove obsolete broken/key-gated/noisy default sources if user hasn't stored a Keychain key for them
        let deprecatedBuiltInIDs: Set<String> = ["builtin-apple-tv-aerials", "builtin-pexels", "builtin-pixabay", "builtin-nasa-space"]
        var migratedSources = state.sources.filter { source in
            if deprecatedBuiltInIDs.contains(source.id) && !WallpaperKeychainStore.hasAPIKey(forSourceID: source.id) {
                return false
            }
            return true
        }
        for builtIn in WallpaperSource.defaultSources {
            if !deletedBuiltInSourceIDs.contains(builtIn.id) && !migratedSources.contains(where: { $0.id == builtIn.id }) {
                migratedSources.append(builtIn)
            }
        }
        self.sources = migratedSources
        self.displayAssignments = state.displayAssignments
        self.metalShadersEnabled = state.metalShadersEnabled
        self.defaultWallpaperID = state.defaultWallpaperID ?? (state.metalShadersEnabled ? "shader-liquidAurora" : Self.noneWallpaperID)
        self.watchedFolderPath = state.watchedFolderPath
        let decodedTabs = state.tabOrder.compactMap { LiveWallpaperSubTab(rawValue: $0) }
        let missingTabs = LiveWallpaperSubTab.allCases.filter { !decodedTabs.contains($0) }
        self.tabOrder = decodedTabs + missingTabs
        self.shaderConfig = state.shaderConfig
        self.powerPolicy = state.powerPolicy
    }

    private func currentPersistedState() -> LiveWallpaperPersistedState {
        LiveWallpaperPersistedState(
            items: libraryItems,
            sources: sources,
            displayAssignments: displayAssignments,
            defaultWallpaperID: defaultWallpaperID,
            watchedFolderPath: watchedFolderPath,
            metalShadersEnabled: metalShadersEnabled,
            tabOrder: tabOrder.map(\.rawValue),
            hiddenWallpaperIDs: hiddenWallpaperIDs,
            deletedBuiltInSourceIDs: deletedBuiltInSourceIDs,
            shaderConfig: shaderConfig,
            powerPolicy: powerPolicy
        )
    }

    private func persist() {
        let state = currentPersistedState()
        let storeRef = store
        persistTask?.cancel()
        persistTask = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(250))
            if Task.isCancelled { return }
            storeRef.saveState(state)
        }
    }
}
