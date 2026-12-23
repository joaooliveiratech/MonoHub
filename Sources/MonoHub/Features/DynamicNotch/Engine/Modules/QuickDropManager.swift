import AppKit
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

enum QuickDropZone: String, CaseIterable, Identifiable, Sendable {
    case airDrop
    case shelf
    case convertWebP
    case convertHEIC
    case convertMP4
    case copyPath

    var id: String { rawValue }

    var title: String {
        switch self {
        case .airDrop: return "AirDrop"
        case .shelf: return localized("Shelf")
        case .convertWebP: return "WebP"
        case .convertHEIC: return "HEIC"
        case .convertMP4: return "MP4"
        case .copyPath: return localized("Copy Path")
        }
    }

    var iconName: String {
        switch self {
        case .airDrop: return "airdrop"
        case .shelf: return "tray.and.arrow.down.fill"
        case .convertWebP: return "photo.badge.arrow.down"
        case .convertHEIC: return "photo.fill"
        case .convertMP4: return "film.fill"
        case .copyPath: return "link"
        }
    }

    var tint: Color {
        switch self {
        case .airDrop: return .blue
        case .shelf: return .teal
        case .convertWebP: return .green
        case .convertHEIC: return .indigo
        case .convertMP4: return .purple
        case .copyPath: return .orange
        }
    }
}

@Observable
@MainActor
final class QuickDropManager {
    static let shared = QuickDropManager()

    private(set) var isDropPanelVisible: Bool = false
    var hoveredZone: QuickDropZone? = nil

    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    @ObservationIgnored private var activeTargets: Int = 0

    static let panelWidth: CGFloat = 510
    static let panelHeight: CGFloat = 86

    private init() {}

    func setTargetActive(_ active: Bool, zone: QuickDropZone? = nil) {
        if active {
            dismissTask?.cancel()
            dismissTask = nil
            activeTargets += 1
            if let zone {
                hoveredZone = zone
            }
            if !isDropPanelVisible {
                NotchHaptics.tap()
                isDropPanelVisible = true
            }
        } else {
            activeTargets = max(0, activeTargets - 1)
            if let zone, hoveredZone == zone {
                hoveredZone = nil
            }
            if activeTargets == 0 {
                scheduleDismiss()
            }
        }
    }

    func dismissImmediately() {
        dismissTask?.cancel()
        dismissTask = nil
        activeTargets = 0
        hoveredZone = nil
        if isDropPanelVisible {
            isDropPanelVisible = false
        }
    }

    private func scheduleDismiss() {
        dismissTask?.cancel()
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(550))
            guard !Task.isCancelled, let self, self.activeTargets == 0 else { return }
            self.hoveredZone = nil
            self.isDropPanelVisible = false
        }
    }

    func performDrop(providers: [NSItemProvider], zone: QuickDropZone) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else {
            dismissImmediately()
            return false
        }

        dismissImmediately()
        NotchHaptics.tap()

        Task { @MainActor in
            let urls = await Self.extractFileURLs(from: fileProviders)
            guard !urls.isEmpty else { return }
            self.handleDroppedURLs(urls, zone: zone)
        }
        return true
    }

    func handleDroppedURLs(_ urls: [URL], zone: QuickDropZone) {
        guard !urls.isEmpty else { return }
        switch zone {
        case .airDrop:
            if !AppInfo.isRunningTests,
               let service = NSSharingService(named: .sendViaAirDrop),
               service.canPerform(withItems: urls) {
                service.perform(withItems: urls)
            }
            let title = urls.count == 1 ? urls[0].lastPathComponent : String(format: localized("%d files"), urls.count)
            LiveActivityCenter.shared.taskDidComplete(
                title: title,
                detail: localized("Sent to AirDrop"),
                kind: .conversion,
                fileURL: urls.first
            )

        case .shelf:
            ShelfManager.shared.addURLs(urls)
            let title = urls.count == 1 ? urls[0].lastPathComponent : String(format: localized("%d files"), urls.count)
            LiveActivityCenter.shared.taskDidComplete(
                title: title,
                detail: localized("Added to Shelf"),
                kind: .conversion,
                fileURL: urls.first
            )

        case .copyPath:
            let joined = urls.map(\.path).joined(separator: "\n")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(joined, forType: .string)
            let title = urls.count == 1 ? urls[0].lastPathComponent : String(format: localized("%d paths copied"), urls.count)
            LiveActivityCenter.shared.taskDidComplete(
                title: title,
                detail: localized("Path copied to clipboard"),
                kind: .conversion,
                fileURL: urls.first
            )

        case .convertWebP:
            convertFiles(urls, preferredImageFormat: .webp, preferVideo: false)

        case .convertHEIC:
            convertFiles(urls, preferredImageFormat: .heic, preferVideo: false)

        case .convertMP4:
            convertFiles(urls, preferredImageFormat: .webp, preferVideo: true)
        }
    }

    private func convertFiles(_ urls: [URL], preferredImageFormat: ImageFormat, preferVideo: Bool) {
        for url in urls {
            let kind = MediaInspector.mediaKind(for: url)
            let taskID = "quickdrop:\(UUID().uuidString)"
            let fileName = url.lastPathComponent

            if kind == .video || (kind == nil && preferVideo) {
                let destURL = Self.uniqueOutputURL(for: url, targetExtension: "mp4")
                DownloadBuildMonitor.shared.upsertExternalTask(
                    id: taskID,
                    kind: .conversion,
                    title: fileName,
                    progress: 0.05,
                    detail: "MP4 • 5%",
                    outputURL: destURL
                )
                Task {
                    do {
                        let options = VideoConversionOptions(preset: .universal1080p, fastStart: true)
                        let result = try await VideoConverterEngine.convert(
                            sourceURL: url,
                            destinationURL: destURL,
                            options: options
                        ) { progress in
                            Task { @MainActor in
                                let pct = Int((min(max(progress, 0), 1) * 100).rounded())
                                DownloadBuildMonitor.shared.upsertExternalTask(
                                    id: taskID,
                                    kind: .conversion,
                                    title: fileName,
                                    progress: progress,
                                    detail: "MP4 • \(pct)%",
                                    outputURL: destURL
                                )
                            }
                        }
                        await MainActor.run {
                            DownloadBuildMonitor.shared.completeExternalTask(
                                id: taskID,
                                title: result.outputURL.lastPathComponent,
                                detail: "MP4 (\(result.savingsText))",
                                kind: .conversion,
                                outputURL: result.outputURL
                            )
                        }
                    } catch {
                        await MainActor.run {
                            DownloadBuildMonitor.shared.removeExternalTask(id: taskID)
                        }
                    }
                }
            } else if kind == .image {
                let targetFormat = preferredImageFormat
                let destURL = Self.uniqueOutputURL(for: url, targetExtension: targetFormat.targetExtension)
                DownloadBuildMonitor.shared.upsertExternalTask(
                    id: taskID,
                    kind: .conversion,
                    title: fileName,
                    progress: 0.15,
                    detail: "\(targetFormat.shortName) • 15%",
                    outputURL: destURL
                )
                Task {
                    do {
                        let options = ImageConversionOptions(format: targetFormat, quality: 0.85, stripEXIF: true)
                        let result = try await ImageConverterEngine.convert(
                            sourceURL: url,
                            destinationURL: destURL,
                            options: options
                        ) { progress in
                            Task { @MainActor in
                                let pct = Int((min(max(progress, 0), 1) * 100).rounded())
                                DownloadBuildMonitor.shared.upsertExternalTask(
                                    id: taskID,
                                    kind: .conversion,
                                    title: fileName,
                                    progress: progress,
                                    detail: "\(targetFormat.shortName) • \(pct)%",
                                    outputURL: destURL
                                )
                            }
                        }
                        await MainActor.run {
                            DownloadBuildMonitor.shared.completeExternalTask(
                                id: taskID,
                                title: result.outputURL.lastPathComponent,
                                detail: "\(targetFormat.shortName) (\(result.savingsText))",
                                kind: .conversion,
                                outputURL: result.outputURL
                            )
                        }
                    } catch {
                        await MainActor.run {
                            DownloadBuildMonitor.shared.removeExternalTask(id: taskID)
                        }
                    }
                }
            } else {
                // Unsupported file type for conversion: stash in Shelf gracefully
                ShelfManager.shared.addURLs([url])
            }
        }
    }

    nonisolated static func uniqueOutputURL(for source: URL, targetExtension: String) -> URL {
        let dir = source.deletingLastPathComponent()
        let stem = source.deletingPathExtension().lastPathComponent
        var candidate = dir.appendingPathComponent("\(stem)_converted.\(targetExtension)")
        var counter = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(stem)_converted_\(counter).\(targetExtension)")
            counter += 1
        }
        return candidate
    }

    private static func extractFileURLs(from providers: [NSItemProvider]) async -> [URL] {
        var collected: [URL] = []
        for provider in providers {
            let url: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { object, _ in
                    if let fileURL = object, fileURL.isFileURL {
                        continuation.resume(returning: fileURL)
                    } else {
                        continuation.resume(returning: nil)
                    }
                }
            }
            if let url {
                collected.append(url)
            }
        }
        return collected
    }
}
