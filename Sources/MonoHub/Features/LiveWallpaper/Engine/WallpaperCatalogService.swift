import Foundation

nonisolated enum WallpaperCatalogError: Error, LocalizedError {
    case invalidURL(String)
    case missingAPIKey(String)
    case httpError(Int)
    case fileTooLarge(Int64)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let raw): return "Invalid URL: \(raw)"
        case .missingAPIKey(let source): return "API key required in Keychain for \(source)."
        case .httpError(let code): return "HTTP error \(code)."
        case .fileTooLarge(let bytes):
            let text = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            return "Skipped video (\(text)) because it exceeds the wallpaper size limit."
        }
    }
}

/// Industry-standard guardrails so only short, lightweight, landscape loops appear as wallpapers.
nonisolated enum WallpaperMediaGuard {
    static let maxDurationSeconds: Double = 90.0
    static let maxDownloadBytes: Int64 = 160 * 1_024 * 1_024 // 160 MB ceiling (covers 30s 4K HEVC)
    static let maxArchiveItemBytes: Int64 = 80 * 1_024 * 1_024
    static let minFileBytes: Int64 = 200_000

    private static let excludedTitleTokens: [String] = [
        "episode", "podcast", "briefing", "conference", "interview",
        "lecture", "webinar", "q&a", "livestream", "full movie", "documentary"
    ]

    static func isSuitableLoop(
        title: String,
        durationSeconds: Double?,
        sizeBytes: Int64?,
        width: Int? = nil,
        height: Int? = nil,
        maxBytes: Int64 = maxDownloadBytes
    ) -> Bool {
        let lower = title.lowercased()
        if excludedTitleTokens.contains(where: { lower.contains($0) }) {
            return false
        }
        if let durationSeconds, durationSeconds > maxDurationSeconds || durationSeconds < 2.0 {
            return false
        }
        if let sizeBytes, sizeBytes > maxBytes || (sizeBytes > 0 && sizeBytes < minFileBytes) {
            return false
        }
        if let width, let height, width > 0, height > 0, height > width {
            return false
        }
        return true
    }

    static func parseRuntimeSeconds(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":").compactMap { Double($0) }
        switch parts.count {
        case 1: return parts[0]
        case 2: return parts[0] * 60 + parts[1]
        case 3: return parts[0] * 3600 + parts[1] * 60 + parts[2]
        default: return nil
        }
    }
}

nonisolated enum WallpaperCatalogService {
    static func fetchItems(
        from source: WallpaperSource,
        searchQuery: String = "",
        apiKey: String? = nil,
        session: URLSession = .shared
    ) async throws -> [CatalogWallpaperItem] {
        guard source.kind.isOnline else { return [] }

        let trimmedEndpoint = source.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEndpoint.isEmpty else {
            throw WallpaperCatalogError.invalidURL(trimmedEndpoint)
        }

        let effectiveQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? source.defaultQuery
            : searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        let request = try buildRequest(source: source, query: effectiveQuery, apiKey: apiKey)
        let (data, response) = try await session.data(for: request)

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw WallpaperCatalogError.httpError(http.statusCode)
        }

        let parsed: [CatalogWallpaperItem]
        switch source.kind {
        case .appleAerialLocal:
            return []
        case .aerialJSON:
            parsed = parseAerialJSON(data: data, source: source)
        case .archiveOrg:
            parsed = parseArchiveOrgJSON(data: data, source: source)
        case .monoHubJSON:
            parsed = parseMonoHubJSON(data: data, source: source)
        case .pexelsAPI:
            parsed = parsePexelsJSON(data: data, source: source)
        case .pixabayAPI:
            parsed = parsePixabayJSON(data: data, source: source)
        }

        // For static JSON feeds (Aerial / Lucid / Custom JSON), apply the user's search query locally
        let trimmedSearch = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSearch.isEmpty && (source.kind == .aerialJSON || source.kind == .monoHubJSON) {
            let terms = trimmedSearch.lowercased().split(separator: " ").map(String.init)
            return parsed.filter { item in
                let haystack = "\(item.title) \(item.subtitle) \(item.category)".lowercased()
                return terms.allSatisfy { haystack.contains($0) }
            }
        }
        return parsed
    }

    /// Resolves indirect URLs (such as `archive-id://<identifier>`) into direct MP4 download/stream URLs.
    static func resolveDirectVideoURL(
        from rawURL: String,
        session: URLSession = .shared
    ) async throws -> URL {
        if rawURL.hasPrefix("archive-id://") {
            let identifier = String(rawURL.dropFirst("archive-id://".count))
            guard let metaURL = URL(string: "https://archive.org/metadata/\(identifier)/files") else {
                throw WallpaperCatalogError.invalidURL(rawURL)
            }
            var request = URLRequest(url: metaURL)
            request.timeoutInterval = 15
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw WallpaperCatalogError.httpError(http.statusCode)
            }
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let files = root["result"] as? [[String: Any]] {
                let mp4s = files.compactMap { entry -> (name: String, size: Int64)? in
                    guard let name = entry["name"] as? String,
                          name.lowercased().hasSuffix(".mp4") else { return nil }
                    let size = Int64((entry["size"] as? String) ?? "0") ?? 0
                    return (name, size)
                }
                // Pick a reasonably sized MP4 (prefer under 80MB for fast download & low RAM)
                let chosen = mp4s
                    .sorted { lhs, rhs in
                        let lGood = lhs.size > 500_000 && lhs.size < 80_000_000
                        let rGood = rhs.size > 500_000 && rhs.size < 80_000_000
                        if lGood != rGood { return lGood }
                        return lhs.size < rhs.size
                    }
                    .first
                if let fileName = chosen?.name,
                   let encoded = fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                   let direct = URL(string: "https://archive.org/download/\(identifier)/\(encoded)") {
                    return direct
                }
            }
            throw WallpaperCatalogError.invalidURL(rawURL)
        }

        guard let url = URL(string: rawURL),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            throw WallpaperCatalogError.invalidURL(rawURL)
        }
        return url
    }

    static func downloadVideo(
        from remoteURLString: String,
        suggestedName: String,
        destinationDirectory: URL,
        session: URLSession = .shared
    ) async throws -> (url: URL, sizeBytes: Int64) {
        let url = try await resolveDirectVideoURL(from: remoteURLString, session: session)

        // Pre-flight size check via HEAD so we never waste bandwidth/disk on huge multi-minute videos
        var headReq = URLRequest(url: url)
        headReq.httpMethod = "HEAD"
        headReq.timeoutInterval = 10
        if let (_, headResp) = try? await session.data(for: headReq),
           let http = headResp as? HTTPURLResponse,
           http.expectedContentLength > WallpaperMediaGuard.maxDownloadBytes {
            throw WallpaperCatalogError.fileTooLarge(http.expectedContentLength)
        }

        let fm = FileManager.default
        try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)

        let (tempURL, response) = try await session.download(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            try? fm.removeItem(at: tempURL)
            throw WallpaperCatalogError.httpError(http.statusCode)
        }

        let extCandidate = url.pathExtension.lowercased()
        let ext = WallpaperLibraryStore.supportedVideoExtensions.contains(extCandidate) ? extCandidate : "mp4"
        let cleanBase = suggestedName
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ ")).inverted)
            .joined()
            .replacingOccurrences(of: " ", with: "_")
        let finalBase = cleanBase.isEmpty ? "wallpaper_\(Int(Date().timeIntervalSince1970))" : String(cleanBase.prefix(64))
        var destinationURL = destinationDirectory.appendingPathComponent("\(finalBase).\(ext)")

        if fm.fileExists(atPath: destinationURL.path) {
            destinationURL = destinationDirectory.appendingPathComponent("\(finalBase)_\(Int(Date().timeIntervalSince1970)).\(ext)")
        }

        try fm.moveItem(at: tempURL, to: destinationURL)
        let size = Int64((try? destinationURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        return (destinationURL, size)
    }

    private static func buildRequest(
        source: WallpaperSource,
        query: String,
        apiKey: String?
    ) throws -> URLRequest {
        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if source.requiresAPIKey && trimmedKey.isEmpty {
            throw WallpaperCatalogError.missingAPIKey(source.name)
        }

        guard var components = URLComponents(string: source.endpointURL) else {
            throw WallpaperCatalogError.invalidURL(source.endpointURL)
        }

        var queryItems = components.queryItems ?? []

        switch source.kind {
        case .pexelsAPI:
            if !query.isEmpty {
                queryItems.removeAll { $0.name == "query" }
                queryItems.append(URLQueryItem(name: "query", value: query))
            }
            queryItems.append(URLQueryItem(name: "orientation", value: "landscape"))
            queryItems.append(URLQueryItem(name: "per_page", value: "24"))
            components.queryItems = queryItems

        case .pixabayAPI:
            queryItems.removeAll { $0.name == "key" || $0.name == "q" }
            queryItems.append(URLQueryItem(name: "key", value: trimmedKey))
            if !query.isEmpty {
                queryItems.append(URLQueryItem(name: "q", value: query))
            }
            queryItems.append(URLQueryItem(name: "per_page", value: "24"))
            components.queryItems = queryItems

        case .monoHubJSON:
            if components.host?.contains("images-api.nasa.gov") == true && !query.isEmpty {
                queryItems.removeAll { $0.name == "q" }
                queryItems.append(URLQueryItem(name: "q", value: query))
                components.queryItems = queryItems
            }

        case .archiveOrg:
            let topic = query.isEmpty ? "vj loop OR pixel art OR synthwave OR cyberpunk" : query
            let q = "mediatype:(movies) AND format:(MPEG4) AND (subject:(\"vj loops\") OR title:(loop) OR title:(wallpaper) OR title:(pixel)) AND (\(topic)) AND -title:(episode OR podcast OR lecture OR briefing)"
            queryItems.removeAll { ["q", "output", "rows", "fl[]", "sort[]"].contains($0.name) }
            queryItems.append(URLQueryItem(name: "q", value: q))
            queryItems.append(URLQueryItem(name: "fl[]", value: "identifier"))
            queryItems.append(URLQueryItem(name: "fl[]", value: "title"))
            queryItems.append(URLQueryItem(name: "fl[]", value: "runtime"))
            queryItems.append(URLQueryItem(name: "fl[]", value: "item_size"))
            queryItems.append(URLQueryItem(name: "sort[]", value: "downloads desc"))
            queryItems.append(URLQueryItem(name: "rows", value: "40"))
            queryItems.append(URLQueryItem(name: "output", value: "json"))
            components.queryItems = queryItems

        case .aerialJSON, .appleAerialLocal:
            break
        }

        guard let finalURL = components.url else {
            throw WallpaperCatalogError.invalidURL(source.endpointURL)
        }

        var request = URLRequest(url: finalURL)
        request.timeoutInterval = 20
        request.setValue("MonoHub/LiveWallpaper", forHTTPHeaderField: "User-Agent")

        if !trimmedKey.isEmpty {
            if source.kind == .pexelsAPI {
                request.setValue(trimmedKey, forHTTPHeaderField: source.customHeaderName.isEmpty ? "Authorization" : source.customHeaderName)
            } else if !source.customHeaderName.isEmpty {
                request.setValue(trimmedKey, forHTTPHeaderField: source.customHeaderName)
            }
        }

        return request
    }

    // MARK: - Parsers (Pure & Unit-Testable)

    static func parseArchiveOrgJSON(data: Data, source: WallpaperSource) -> [CatalogWallpaperItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = root["response"] as? [String: Any],
              let docs = response["docs"] as? [[String: Any]] else {
            return []
        }

        return docs.compactMap { doc in
            guard let identifier = doc["identifier"] as? String, !identifier.isEmpty else {
                return nil
            }
            let title = (doc["title"] as? String) ?? identifier
            let duration = WallpaperMediaGuard.parseRuntimeSeconds(doc["runtime"] as? String)
            let sizeBytes: Int64?
            if let num = doc["item_size"] as? NSNumber {
                sizeBytes = num.int64Value
            } else if let str = doc["item_size"] as? String {
                sizeBytes = Int64(str)
            } else {
                sizeBytes = nil
            }

            guard WallpaperMediaGuard.isSuitableLoop(
                title: title,
                durationSeconds: duration,
                sizeBytes: sizeBytes,
                maxBytes: WallpaperMediaGuard.maxArchiveItemBytes
            ) else {
                return nil
            }

            return CatalogWallpaperItem(
                id: "\(source.id)-\(identifier)",
                title: title,
                subtitle: duration.map { "\(Int($0.rounded()))s · Internet Archive" } ?? "Internet Archive · MP4",
                category: source.defaultCategory,
                videoURL: "archive-id://\(identifier)",
                thumbnailURL: "https://archive.org/services/img/\(identifier)",
                sourceID: source.id,
                sourceName: source.name,
                resolutionLabel: "MP4",
                codecLabel: "H.264",
                durationSeconds: duration
            )
        }
    }

    static func parseAerialJSON(data: Data, source: WallpaperSource) -> [CatalogWallpaperItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }

        var rawAssets: [[String: Any]] = []
        if let dict = root as? [String: Any], let assets = dict["assets"] as? [[String: Any]] {
            rawAssets = assets
        } else if let array = root as? [[String: Any]] {
            for item in array {
                if let nested = item["assets"] as? [[String: Any]] {
                    rawAssets.append(contentsOf: nested)
                } else {
                    rawAssets.append(item)
                }
            }
        }

        let prefer4K = source.preferredQuality == .uhd4K
        let preferredKeys = prefer4K
            ? ["url-4K-SDR-240FPS", "url-4K-SDR", "url-4K-HDR", "url-1080-SDR", "url-1080-H264", "url"]
            : ["url-1080-SDR", "url-1080-H264", "url-4K-SDR", "url-4K-SDR-240FPS", "url"]

        var results: [CatalogWallpaperItem] = []
        for asset in rawAssets {
            let id = (asset["id"] as? String) ?? UUID().uuidString
            let title = (asset["accessibilityLabel"] as? String)
                ?? (asset["name"] as? String)
                ?? (asset["title"] as? String)
                ?? "Aerial Video"
            let timeOfDay = (asset["timeOfDay"] as? String) ?? ""
            let chosenKey = preferredKeys.first { (asset[$0] as? String)?.isEmpty == false }
            guard let chosenKey, let rawURL = asset[chosenKey] as? String else { continue }

            let normalizedURL = rawURL.replacingOccurrences(of: "http://", with: "https://")
            let resLabel = chosenKey.contains("4K") ? "4K" : "1080p"
            let codecLabel = chosenKey.contains("H264") ? "H.264" : "HEVC"

            results.append(CatalogWallpaperItem(
                id: "\(source.id)-\(id)",
                title: title,
                subtitle: timeOfDay.isEmpty ? source.name : timeOfDay.capitalized,
                category: source.defaultCategory,
                videoURL: normalizedURL,
                thumbnailURL: asset["thumbnail"] as? String,
                sourceID: source.id,
                sourceName: source.name,
                resolutionLabel: resLabel,
                codecLabel: codecLabel
            ))
        }
        return results
    }

    static func parseMonoHubJSON(data: Data, source: WallpaperSource) -> [CatalogWallpaperItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }

        // Support NASA Images API format (`collection.items`)
        if let dict = root as? [String: Any],
           let collection = dict["collection"] as? [String: Any],
           let items = collection["items"] as? [[String: Any]] {
            return items.prefix(24).compactMap { entry in
                guard let dataList = entry["data"] as? [[String: Any]],
                      let meta = dataList.first,
                      let title = meta["title"] as? String,
                      let nasaID = meta["nasa_id"] as? String else {
                    return nil
                }
                let thumb = (entry["links"] as? [[String: Any]])?.first?["href"] as? String
                let videoURL = "https://images-assets.nasa.gov/video/\(nasaID)/\(nasaID)~medium.mp4"
                return CatalogWallpaperItem(
                    id: "\(source.id)-\(nasaID)",
                    title: title,
                    subtitle: "NASA Public Domain",
                    category: source.defaultCategory,
                    videoURL: videoURL,
                    thumbnailURL: thumb,
                    sourceID: source.id,
                    sourceName: source.name,
                    resolutionLabel: "HD",
                    codecLabel: "MP4"
                )
            }
        }

        // Standard MonoHub JSON feed: array or `{ "items": [...] }`
        let rawItems: [[String: Any]]
        if let array = root as? [[String: Any]] {
            rawItems = array
        } else if let dict = root as? [String: Any], let array = dict["items"] as? [[String: Any]] {
            rawItems = array
        } else if let dict = root as? [String: Any], let array = dict["wallpapers"] as? [[String: Any]] {
            rawItems = array
        } else {
            return []
        }

        return rawItems.compactMap { entry in
            guard let videoURL = (entry["videoURL"] as? String) ?? (entry["url"] as? String),
                  !videoURL.isEmpty else {
                return nil
            }
            let title = (entry["title"] as? String) ?? (entry["name"] as? String) ?? "Untitled Wallpaper"
            let duration = entry["duration"] as? Double
            let sizeBytes = (entry["bytes"] as? NSNumber)?.int64Value
            let width = entry["width"] as? Int
            let height = entry["height"] as? Int

            guard WallpaperMediaGuard.isSuitableLoop(
                title: title,
                durationSeconds: duration,
                sizeBytes: sizeBytes,
                width: width,
                height: height
            ) else {
                return nil
            }

            let id = (entry["id"] as? String) ?? WallpaperStableID.make(prefix: source.id, seed: videoURL)
            let collection = entry["collection"] as? String
            let resLabel: String?
            if let explicit = entry["resolution"] as? String {
                resLabel = explicit
            } else if let width {
                resLabel = width >= 3000 ? "4K" : (width >= 1800 ? "1080p" : "\(width)p")
            } else {
                resLabel = nil
            }
            let codec = (entry["codec"] as? String)?.uppercased()
            let thumb = (entry["thumbnailURL"] as? String)
                ?? (entry["thumbnail"] as? String)
                ?? (entry["thumb"] as? String)

            return CatalogWallpaperItem(
                id: id,
                title: title,
                subtitle: (entry["subtitle"] as? String) ?? collection ?? source.name,
                category: (entry["category"] as? String) ?? collection ?? source.defaultCategory,
                videoURL: videoURL,
                thumbnailURL: thumb,
                sourceID: source.id,
                sourceName: source.name,
                resolutionLabel: resLabel,
                codecLabel: codec,
                durationSeconds: duration
            )
        }
    }

    static func parsePexelsJSON(data: Data, source: WallpaperSource) -> [CatalogWallpaperItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let videos = root["videos"] as? [[String: Any]] else {
            return []
        }

        let targetWidth = source.preferredQuality == .uhd4K ? 3840 : 1920

        return videos.compactMap { video in
            guard let files = video["video_files"] as? [[String: Any]], !files.isEmpty else {
                return nil
            }
            let mp4Files = files.filter { (($0["file_type"] as? String) ?? "").contains("mp4") }
            let candidates = mp4Files.isEmpty ? files : mp4Files
            let chosen = candidates.min { lhs, rhs in
                let lw = (lhs["width"] as? Int) ?? 0
                let rw = (rhs["width"] as? Int) ?? 0
                return abs(lw - targetWidth) < abs(rw - targetWidth)
            }
            guard let chosen, let link = chosen["link"] as? String else { return nil }

            let idString = (video["id"] as? Int).map(String.init) ?? WallpaperStableID.make(prefix: "px", seed: link)
            let user = (video["user"] as? [String: Any])?["name"] as? String ?? "Pexels"
            let width = (chosen["width"] as? Int) ?? 1920
            let height = (chosen["height"] as? Int) ?? 1080
            let duration = video["duration"] as? Double

            guard WallpaperMediaGuard.isSuitableLoop(
                title: user,
                durationSeconds: duration,
                sizeBytes: nil,
                width: width,
                height: height
            ) else {
                return nil
            }

            return CatalogWallpaperItem(
                id: "\(source.id)-\(idString)",
                title: "Pexels #\(idString) · \(user)",
                subtitle: "\(width)×\(height)",
                category: source.defaultCategory,
                videoURL: link,
                thumbnailURL: video["image"] as? String,
                sourceID: source.id,
                sourceName: source.name,
                resolutionLabel: width >= 3000 ? "4K" : "1080p",
                codecLabel: "MP4",
                durationSeconds: duration
            )
        }
    }

    static func parsePixabayJSON(data: Data, source: WallpaperSource) -> [CatalogWallpaperItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hits = root["hits"] as? [[String: Any]] else {
            return []
        }

        return hits.compactMap { hit in
            guard let videos = hit["videos"] as? [String: Any] else { return nil }
            let preferredKey = source.preferredQuality == .uhd4K ? "large" : "medium"
            let chosen = (videos[preferredKey] as? [String: Any])
                ?? (videos["medium"] as? [String: Any])
                ?? (videos["large"] as? [String: Any])
                ?? (videos["small"] as? [String: Any])
            guard let chosen, let url = chosen["url"] as? String, !url.isEmpty else { return nil }

            let idString = (hit["id"] as? Int).map(String.init) ?? WallpaperStableID.make(prefix: "pb", seed: url)
            let tags = (hit["tags"] as? String) ?? "Pixabay Loop"
            let width = (chosen["width"] as? Int) ?? 1920
            let height = (chosen["height"] as? Int) ?? 1080
            let duration = hit["duration"] as? Double

            guard WallpaperMediaGuard.isSuitableLoop(
                title: tags,
                durationSeconds: duration,
                sizeBytes: nil,
                width: width,
                height: height
            ) else {
                return nil
            }

            return CatalogWallpaperItem(
                id: "\(source.id)-\(idString)",
                title: tags.capitalized,
                subtitle: "\(width)×\(height)",
                category: source.defaultCategory,
                videoURL: url,
                thumbnailURL: chosen["thumbnail"] as? String,
                sourceID: source.id,
                sourceName: source.name,
                resolutionLabel: width >= 3000 ? "4K" : "1080p",
                codecLabel: "MP4",
                durationSeconds: duration
            )
        }
    }
}
