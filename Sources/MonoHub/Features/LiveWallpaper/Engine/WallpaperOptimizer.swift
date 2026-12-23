import AVFoundation
import Foundation

nonisolated enum WallpaperOptimizerError: Error, LocalizedError {
    case missingSourceFile
    case noVideoTrack
    case exportSessionCreationFailed

    var errorDescription: String? {
        switch self {
        case .missingSourceFile: return "Source video file not found."
        case .noVideoTrack: return "The selected file does not contain a video track."
        case .exportSessionCreationFailed: return "Could not create Apple Silicon HEVC export session."
        }
    }
}

nonisolated struct WallpaperOptimizationResult: Sendable {
    let outputURL: URL
    let originalBytes: Int64
    let optimizedBytes: Int64
    let resolutionLabel: String
}

nonisolated enum WallpaperOptimizer {
    static func optimizeForBattery(
        sourceURL: URL,
        destinationDirectory: URL,
        maxResolution: WallpaperPreferredQuality = .hd1080
    ) async throws -> WallpaperOptimizationResult {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw WallpaperOptimizerError.missingSourceFile
        }
        try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)

        let originalSize = Int64((try? sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let asset = AVURLAsset(url: sourceURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let sourceVideoTrack = videoTracks.first else {
            throw WallpaperOptimizerError.noVideoTrack
        }

        let duration = try await asset.load(.duration)
        let composition = AVMutableComposition()
        guard let compTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw WallpaperOptimizerError.exportSessionCreationFailed
        }

        // Video-only composition (audio track intentionally stripped for lower RAM & battery usage)
        try compTrack.insertTimeRange(
            CMTimeRange(start: .zero, duration: duration),
            of: sourceVideoTrack,
            at: .zero
        )
        compTrack.preferredTransform = try await sourceVideoTrack.load(.preferredTransform)

        let presetName: String = (maxResolution == .uhd4K)
            ? AVAssetExportPresetHEVC3840x2160
            : AVAssetExportPresetHEVC1920x1080

        let safeBase = sourceURL.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: " ", with: "_")
        let outputURL = destinationDirectory.appendingPathComponent("\(safeBase)_hevc_opt.mov")
        if fm.fileExists(atPath: outputURL.path) {
            try fm.removeItem(at: outputURL)
        }

        guard let session = AVAssetExportSession(asset: composition, presetName: presetName) else {
            throw WallpaperOptimizerError.exportSessionCreationFailed
        }
        session.shouldOptimizeForNetworkUse = false

        try await session.export(to: outputURL, as: .mov)

        let optimizedSize = Int64((try? outputURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        return WallpaperOptimizationResult(
            outputURL: outputURL,
            originalBytes: originalSize,
            optimizedBytes: optimizedSize,
            resolutionLabel: maxResolution == .uhd4K ? "4K HEVC" : "1080p HEVC"
        )
    }
}
