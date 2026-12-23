import Foundation

nonisolated struct LiveWallpaperPersistedState: Codable, Sendable {
    var items: [WallpaperItem]
    var sources: [WallpaperSource]
    var displayAssignments: [String: String]
    var defaultWallpaperID: String?
    var watchedFolderPath: String?
    var metalShadersEnabled: Bool
    var tabOrder: [String]
    var hiddenWallpaperIDs: Set<String>
    var deletedBuiltInSourceIDs: Set<String>
    var shaderConfig: MetalShaderConfig
    var powerPolicy: WallpaperPowerPolicy

    init(
        items: [WallpaperItem] = [],
        sources: [WallpaperSource] = WallpaperSource.defaultSources,
        displayAssignments: [String: String] = [:],
        defaultWallpaperID: String? = "shader-liquidAurora",
        watchedFolderPath: String? = nil,
        metalShadersEnabled: Bool = true,
        tabOrder: [String] = ["library", "catalog", "shaders", "sources", "power"],
        hiddenWallpaperIDs: Set<String> = [],
        deletedBuiltInSourceIDs: Set<String> = [],
        shaderConfig: MetalShaderConfig = .default,
        powerPolicy: WallpaperPowerPolicy = .default
    ) {
        self.items = items
        self.sources = sources
        self.displayAssignments = displayAssignments
        self.defaultWallpaperID = defaultWallpaperID
        self.watchedFolderPath = watchedFolderPath
        self.metalShadersEnabled = metalShadersEnabled
        self.tabOrder = tabOrder
        self.hiddenWallpaperIDs = hiddenWallpaperIDs
        self.deletedBuiltInSourceIDs = deletedBuiltInSourceIDs
        self.shaderConfig = shaderConfig
        self.powerPolicy = powerPolicy
    }

    enum CodingKeys: String, CodingKey {
        case items, sources, displayAssignments, defaultWallpaperID, watchedFolderPath, metalShadersEnabled, tabOrder, hiddenWallpaperIDs, deletedBuiltInSourceIDs, shaderConfig, powerPolicy
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.items = try c.decodeIfPresent([WallpaperItem].self, forKey: .items) ?? []
        self.sources = try c.decodeIfPresent([WallpaperSource].self, forKey: .sources) ?? WallpaperSource.defaultSources
        self.displayAssignments = try c.decodeIfPresent([String: String].self, forKey: .displayAssignments) ?? [:]
        self.defaultWallpaperID = try c.decodeIfPresent(String.self, forKey: .defaultWallpaperID)
        self.watchedFolderPath = try c.decodeIfPresent(String.self, forKey: .watchedFolderPath)
        self.metalShadersEnabled = try c.decodeIfPresent(Bool.self, forKey: .metalShadersEnabled) ?? true
        self.tabOrder = try c.decodeIfPresent([String].self, forKey: .tabOrder) ?? ["library", "catalog", "shaders", "sources", "power"]
        self.hiddenWallpaperIDs = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenWallpaperIDs) ?? []
        self.deletedBuiltInSourceIDs = try c.decodeIfPresent(Set<String>.self, forKey: .deletedBuiltInSourceIDs) ?? []
        self.shaderConfig = try c.decodeIfPresent(MetalShaderConfig.self, forKey: .shaderConfig) ?? .default
        self.powerPolicy = try c.decodeIfPresent(WallpaperPowerPolicy.self, forKey: .powerPolicy) ?? .default
    }
}

nonisolated final class WallpaperLibraryStore: Sendable {
    static let supportedVideoExtensions: Set<String> = ["mp4", "mov", "m4v", "hevc"]

    let baseDirectory: URL
    let downloadsDirectory: URL
    let optimizedDirectory: URL
    let stateFileURL: URL

    init(baseDirectory: URL? = nil) {
        let root: URL
        if let baseDirectory {
            root = baseDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            root = appSupport.appendingPathComponent("MonoHub/LiveWallpaper", isDirectory: true)
        }
        self.baseDirectory = root
        self.downloadsDirectory = root.appendingPathComponent("Downloads", isDirectory: true)
        self.optimizedDirectory = root.appendingPathComponent("Optimized", isDirectory: true)
        self.stateFileURL = root.appendingPathComponent("state.json", isDirectory: false)
    }

    func ensureDirectories() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: optimizedDirectory, withIntermediateDirectories: true)
    }

    func loadState() -> LiveWallpaperPersistedState {
        guard let data = try? Data(contentsOf: stateFileURL),
              let decoded = try? JSONDecoder().decode(LiveWallpaperPersistedState.self, from: data) else {
            return LiveWallpaperPersistedState()
        }
        return decoded
    }

    func saveState(_ state: LiveWallpaperPersistedState) {
        do {
            try ensureDirectories()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(state)
            try data.write(to: stateFileURL, options: .atomic)
        } catch {
            // Best effort persistence
        }
    }

    func scanLocalAppleAerials(at directoryPath: String = "/Library/Application Support/com.apple.idleassetsd/Customer") -> [WallpaperItem] {
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: directoryPath, isDirectory: true)
        guard fm.fileExists(atPath: rootURL.path) else { return [] }

        var found: [WallpaperItem] = []
        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        for case let fileURL as URL in enumerator {
            guard Self.supportedVideoExtensions.contains(fileURL.pathExtension.lowercased()) else {
                continue
            }
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let size = Int64(values?.fileSize ?? 0)
            guard size > 1_000_000 else { continue }

            let name = fileURL.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: "-", with: " ")
                .replacingOccurrences(of: "_", with: " ")
            found.append(WallpaperItem(
                id: "apple-aerial-\(fileURL.lastPathComponent)",
                title: name,
                subtitle: "macOS Apple Aerial",
                kind: .appleAerial,
                category: "Aerials",
                filePath: fileURL.path,
                sourceID: "builtin-apple-aerials-local",
                fileSizeBytes: size,
                resolutionLabel: "4K Aerial",
                codecLabel: "HEVC",
                isOptimizedForBattery: true
            ))
        }

        return found.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func scanFolder(at folderURL: URL) -> [WallpaperItem] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folderURL.path) else { return [] }

        var items: [WallpaperItem] = []
        guard let enumerator = fm.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        for case let fileURL as URL in enumerator {
            guard Self.supportedVideoExtensions.contains(fileURL.pathExtension.lowercased()) else {
                continue
            }
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let size = Int64(values?.fileSize ?? 0)
            items.append(makeLocalVideoItem(from: fileURL, sizeBytes: size))
        }

        return items
    }

    func makeLocalVideoItem(from fileURL: URL, sizeBytes: Int64? = nil) -> WallpaperItem {
        let size: Int64
        if let sizeBytes {
            size = sizeBytes
        } else {
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
            size = Int64(values?.fileSize ?? 0)
        }
        let title = fileURL.deletingPathExtension().lastPathComponent
        return WallpaperItem(
            id: WallpaperStableID.make(prefix: "local", seed: fileURL.path),
            title: title,
            subtitle: fileURL.deletingLastPathComponent().lastPathComponent,
            kind: .localVideo,
            category: "Local",
            filePath: fileURL.path,
            fileSizeBytes: size,
            codecLabel: fileURL.pathExtension.uppercased(),
            isOptimizedForBattery: false
        )
    }

    func totalCacheSizeBytes() -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for dir in [downloadsDirectory, optimizedDirectory] {
            guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { continue }
            for case let fileURL as URL in enumerator {
                if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    total += Int64(size)
                }
            }
        }
        return total
    }
}
