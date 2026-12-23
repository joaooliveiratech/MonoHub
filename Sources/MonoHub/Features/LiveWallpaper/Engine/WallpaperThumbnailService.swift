import AppKit
import AVFoundation
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

private actor ThumbnailConcurrencyLimiter {
    static let httpDownloads = ThumbnailConcurrencyLimiter(maxConcurrent: 4)
    static let videoExtractions = ThumbnailConcurrencyLimiter(maxConcurrent: 2)

    private let maxConcurrent: Int
    private var activeCount = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(maxConcurrent: Int) {
        self.maxConcurrent = maxConcurrent
    }

    func acquire() async {
        if activeCount < maxConcurrent {
            activeCount += 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            activeCount = max(0, activeCount - 1)
        }
    }
}

nonisolated enum WallpaperThumbnailService {
    private static let maxThumbnailPixelSize = 480

    private nonisolated(unsafe) static let memoryCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 80
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()

    private static var diskCacheDir: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("com.antigravity.monohub/WallpaperThumbnails", isDirectory: true)
    }

    static func clearMemoryCache() {
        memoryCache.removeAllObjects()
    }

    static func thumbnail(thumbnailURL: String?, videoURL: String?, localFileURL: URL?) async -> NSImage? {
        guard LiveWallpaperGate.isOpen else { return nil }

        let keySource = thumbnailURL ?? localFileURL?.path ?? videoURL ?? ""
        guard !keySource.isEmpty else { return nil }
        let cacheKey = sha256Hex(keySource)

        if let cached = memoryCache.object(forKey: cacheKey as NSString) {
            return cached
        }

        let diskURL = diskCacheDir.appendingPathComponent("\(cacheKey).jpg")
        if FileManager.default.fileExists(atPath: diskURL.path),
           let diskCG = downsampleImage(at: diskURL, maxPixelSize: maxThumbnailPixelSize) {
            let diskImage = NSImage(cgImage: diskCG, size: NSSize(width: diskCG.width, height: diskCG.height))
            cacheInMemory(diskImage, cgImage: diskCG, key: cacheKey)
            return diskImage
        }

        guard !Task.isCancelled, LiveWallpaperGate.isOpen else { return nil }

        // 1. Prefer explicit remote thumbnail image URL (fast & light: Lucid, Pexels, Pixabay, Custom JSON)
        if let thumbStr = thumbnailURL,
           let url = URL(string: thumbStr),
           let scheme = url.scheme?.lowercased(),
           scheme == "https" || scheme == "http" {
            await ThumbnailConcurrencyLimiter.httpDownloads.acquire()
            let cgImage = await downloadDownsampledImage(from: url)
            await ThumbnailConcurrencyLimiter.httpDownloads.release()

            if let cgImage {
                let img = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                store(img, cgImage: cgImage, key: cacheKey, diskURL: diskURL)
                return img
            }
        }

        guard !Task.isCancelled, LiveWallpaperGate.isOpen else { return nil }

        // 2. Local video file frame extraction
        if let localFileURL, FileManager.default.fileExists(atPath: localFileURL.path) {
            await ThumbnailConcurrencyLimiter.videoExtractions.acquire()
            let cgImage = await extractVideoFrame(from: localFileURL)
            await ThumbnailConcurrencyLimiter.videoExtractions.release()

            if let cgImage {
                let img = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                store(img, cgImage: cgImage, key: cacheKey, diskURL: diskURL)
                return img
            }
        }

        guard !Task.isCancelled, LiveWallpaperGate.isOpen else { return nil }

        // 3. Remote video first-keyframe extraction (for feeds like Aerial Community without thumbnailURL)
        if let videoStr = videoURL,
           let url = URL(string: videoStr),
           let scheme = url.scheme?.lowercased(),
           scheme == "https" || scheme == "http" {
            await ThumbnailConcurrencyLimiter.videoExtractions.acquire()
            let cgImage = await extractVideoFrame(from: url)
            await ThumbnailConcurrencyLimiter.videoExtractions.release()

            if let cgImage {
                let img = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                store(img, cgImage: cgImage, key: cacheKey, diskURL: diskURL)
                return img
            }
        }

        return nil
    }

    private static func downloadDownsampledImage(from url: URL) async -> CGImage? {
        guard !Task.isCancelled, LiveWallpaperGate.isOpen else { return nil }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            let (data, response) = try await URLSession.shared.data(for: request)
            guard !Task.isCancelled, LiveWallpaperGate.isOpen else { return nil }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            return downsampleImage(data: data, maxPixelSize: maxThumbnailPixelSize)
        } catch {
            return nil
        }
    }

    private static func extractVideoFrame(from url: URL) async -> CGImage? {
        guard !Task.isCancelled, LiveWallpaperGate.isOpen else { return nil }
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetPreferPreciseDurationAndTimingKey: false
        ])
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 400, height: 225)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)

        let targetTime = CMTime(seconds: 1.5, preferredTimescale: 600)
        do {
            let (cgImage, _) = try await generator.image(at: targetTime)
            guard !Task.isCancelled, LiveWallpaperGate.isOpen else { return nil }
            return cgImage
        } catch {
            do {
                let (cgImage, _) = try await generator.image(at: .zero)
                guard !Task.isCancelled, LiveWallpaperGate.isOpen else { return nil }
                return cgImage
            } catch {
                return nil
            }
        }
    }

    private static func downsampleImage(data: Data, maxPixelSize: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        return createThumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    private static func downsampleImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        return createThumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    private static func createThumbnail(from source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func cacheInMemory(_ image: NSImage, cgImage: CGImage, key: String) {
        let cost = cgImage.bytesPerRow * cgImage.height
        memoryCache.setObject(image, forKey: key as NSString, cost: max(1, cost))
    }

    private static func store(_ image: NSImage, cgImage: CGImage, key: String, diskURL: URL) {
        cacheInMemory(image, cgImage: cgImage, key: key)
        try? FileManager.default.createDirectory(at: diskCacheDir, withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(
            diskURL as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return
        }
        let properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.72]
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        CGImageDestinationFinalize(destination)
    }

    private static func sha256Hex(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
