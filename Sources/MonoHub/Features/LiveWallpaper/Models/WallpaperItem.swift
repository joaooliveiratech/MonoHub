import CryptoKit
import Foundation

nonisolated enum WallpaperStableID {
    static func make(prefix: String, seed: String) -> String {
        let digest = SHA256.hash(data: Data(seed.utf8))
        let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\(prefix)-\(hex)"
    }
}

nonisolated struct WallpaperCatalogPage<Element: Sendable>: Sendable {
    static var defaultPageSize: Int { 24 }

    let items: [Element]
    let currentPage: Int
    let totalPages: Int
    let totalItems: Int
    let pageSize: Int
    let startIndex: Int
    let endIndex: Int

    var hasPrevious: Bool { currentPage > 1 }
    var hasNext: Bool { currentPage < totalPages }

    init(allItems: [Element], page: Int, pageSize: Int = 24) {
        let safeSize = max(1, pageSize)
        let total = allItems.count
        let pages = max(1, (total + safeSize - 1) / safeSize)
        let clampedPage = max(1, min(page, pages))
        let lower = (clampedPage - 1) * safeSize
        let upper = min(total, lower + safeSize)

        self.totalItems = total
        self.pageSize = safeSize
        self.totalPages = pages
        self.currentPage = clampedPage
        self.startIndex = total == 0 ? 0 : (lower + 1)
        self.endIndex = upper
        self.items = lower < upper ? Array(allItems[lower..<upper]) : []
    }

    /// Compact list of page numbers to display (nil represents an ellipsis gap).
    var visiblePageTokens: [Int?] {
        guard totalPages > 7 else {
            return (1...totalPages).map { Optional($0) }
        }
        var tokens: [Int?] = [1]
        let windowStart = max(2, currentPage - 1)
        let windowEnd = min(totalPages - 1, currentPage + 1)

        if windowStart > 2 { tokens.append(nil) }
        for p in windowStart...windowEnd { tokens.append(p) }
        if windowEnd < totalPages - 1 { tokens.append(nil) }
        tokens.append(totalPages)
        return tokens
    }
}

nonisolated enum WallpaperKind: String, Codable, CaseIterable, Sendable, Hashable {
    case localVideo
    case appleAerial
    case downloadedVideo
    case metalShader

    var isVideo: Bool {
        self != .metalShader
    }
}

nonisolated struct WallpaperItem: Identifiable, Codable, Sendable, Hashable {
    let id: String
    var title: String
    var subtitle: String
    var kind: WallpaperKind
    var category: String
    var filePath: String?
    var remoteURL: String?
    var thumbnailURL: String?
    var sourceID: String?
    var shaderPreset: MetalShaderPresetID?
    var fileSizeBytes: Int64?
    var resolutionLabel: String?
    var codecLabel: String?
    var isOptimizedForBattery: Bool
    var addedAt: Date

    init(
        id: String = UUID().uuidString,
        title: String,
        subtitle: String = "",
        kind: WallpaperKind,
        category: String = "General",
        filePath: String? = nil,
        remoteURL: String? = nil,
        thumbnailURL: String? = nil,
        sourceID: String? = nil,
        shaderPreset: MetalShaderPresetID? = nil,
        fileSizeBytes: Int64? = nil,
        resolutionLabel: String? = nil,
        codecLabel: String? = nil,
        isOptimizedForBattery: Bool = false,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.category = category
        self.filePath = filePath
        self.remoteURL = remoteURL
        self.thumbnailURL = thumbnailURL
        self.sourceID = sourceID
        self.shaderPreset = shaderPreset
        self.fileSizeBytes = fileSizeBytes
        self.resolutionLabel = resolutionLabel
        self.codecLabel = codecLabel
        self.isOptimizedForBattery = isOptimizedForBattery
        self.addedAt = addedAt
    }

    var fileURL: URL? {
        guard let filePath else { return nil }
        return URL(fileURLWithPath: filePath)
    }

    var fileExists: Bool {
        guard let filePath else { return kind == .metalShader }
        return FileManager.default.fileExists(atPath: filePath)
    }
}

nonisolated struct CatalogWallpaperItem: Identifiable, Codable, Sendable, Hashable {
    let id: String
    var title: String
    var subtitle: String
    var category: String
    var videoURL: String
    var thumbnailURL: String?
    var sourceID: String
    var sourceName: String
    var resolutionLabel: String?
    var codecLabel: String?
    var durationSeconds: Double?
}
