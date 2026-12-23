import Foundation

nonisolated enum WallpaperSourceKind: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case appleAerialLocal
    case aerialJSON
    case archiveOrg
    case monoHubJSON
    case pexelsAPI
    case pixabayAPI

    var id: String { rawValue }

    @MainActor var displayName: String {
        switch self {
        case .appleAerialLocal: return localized("macOS Local Aerials")
        case .aerialJSON: return localized("Aerial JSON Feed")
        case .archiveOrg: return localized("Internet Archive (Public)")
        case .monoHubJSON: return localized("Custom JSON Feed")
        case .pexelsAPI: return localized("Pexels Video API")
        case .pixabayAPI: return localized("Pixabay Video API")
        }
    }

    var isOnline: Bool {
        self != .appleAerialLocal
    }

    var supportsAPIKey: Bool {
        self == .pexelsAPI || self == .pixabayAPI || self == .monoHubJSON
    }
}

nonisolated enum WallpaperPreferredQuality: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case hd1080
    case uhd4K

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hd1080: return "1080p (Battery Saver)"
        case .uhd4K: return "4K HEVC"
        }
    }
}

nonisolated struct WallpaperSource: Identifiable, Codable, Sendable, Hashable {
    let id: String
    var name: String
    var kind: WallpaperSourceKind
    var endpointURL: String
    var defaultQuery: String
    var defaultCategory: String
    var isEnabled: Bool
    var isBuiltIn: Bool
    var requiresAPIKey: Bool
    var preferredQuality: WallpaperPreferredQuality
    var customHeaderName: String
    var notes: String

    init(
        id: String = UUID().uuidString,
        name: String,
        kind: WallpaperSourceKind,
        endpointURL: String,
        defaultQuery: String = "",
        defaultCategory: String = "Nature",
        isEnabled: Bool = true,
        isBuiltIn: Bool = false,
        requiresAPIKey: Bool = false,
        preferredQuality: WallpaperPreferredQuality = .hd1080,
        customHeaderName: String = "",
        notes: String = ""
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.endpointURL = endpointURL
        self.defaultQuery = defaultQuery
        self.defaultCategory = defaultCategory
        self.isEnabled = isEnabled
        self.isBuiltIn = isBuiltIn
        self.requiresAPIKey = requiresAPIKey
        self.preferredQuality = preferredQuality
        self.customHeaderName = customHeaderName
        self.notes = notes
    }

    static var defaultSources: [WallpaperSource] {
        [
            WallpaperSource(
                id: "builtin-apple-aerials-local",
                name: "Apple Aerials (macOS Local)",
                kind: .appleAerialLocal,
                endpointURL: "/Library/Application Support/com.apple.idleassetsd/Customer",
                defaultCategory: "Aerials",
                isEnabled: true,
                isBuiltIn: true,
                requiresAPIKey: false,
                preferredQuality: .uhd4K,
                notes: "Reads 4K HEVC Aerials already downloaded by macOS with zero network usage."
            ),
            WallpaperSource(
                id: "builtin-aerial-community",
                name: "Aerial Community (HEVC)",
                kind: .aerialJSON,
                endpointURL: "https://raw.githubusercontent.com/AerialScreensaver/AerialCommunity/master/entries.json",
                defaultCategory: "Aerials",
                isEnabled: true,
                isBuiltIn: true,
                requiresAPIKey: false,
                preferredQuality: .hd1080,
                notes: "Open community-contributed short aerial loops in HEVC and H.264."
            ),
            WallpaperSource(
                id: "builtin-lucid-curated",
                name: "Lucid Curated (ESA/Webb, NASA & Nature)",
                kind: .monoHubJSON,
                endpointURL: "https://raw.githubusercontent.com/jedbrnth-eng/lucid-live-wallpaper/main/catalog.json",
                defaultCategory: "Space & Nature",
                isEnabled: true,
                isBuiltIn: true,
                requiresAPIKey: false,
                preferredQuality: .uhd4K,
                notes: "Curated short 25–30fps HEVC loops from ESA/Webb, NASA, Hubble, ESO & Wikimedia (no API key)."
            ),
            WallpaperSource(
                id: "builtin-archive-pixel-nerd",
                name: "Internet Archive · Short Pixel & VJ Loops",
                kind: .archiveOrg,
                endpointURL: "https://archive.org/advancedsearch.php",
                defaultQuery: "vj loop OR pixel art OR synthwave OR cyberpunk",
                defaultCategory: "Pixel & Retro",
                isEnabled: true,
                isBuiltIn: true,
                requiresAPIKey: false,
                preferredQuality: .hd1080,
                notes: "Filtered short MP4 loops (<= 90s, <= 80 MB): pixel art, synthwave, cyberpunk & VJ loops."
            )
        ]
    }
}
