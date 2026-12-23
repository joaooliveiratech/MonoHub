import AppKit
import AVFoundation
import SwiftUI

struct WallpaperThumbnailView: View {
    let thumbnailURL: String?
    let videoURL: String?
    let localFileURL: URL?
    let fallbackSymbol: String
    var height: CGFloat = 128

    @State private var image: NSImage?
    @State private var isLoading = true

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.indigo.opacity(0.24), Color.blue.opacity(0.14), Color.black.opacity(0.32)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: height)
                    .clipped()
                    .transition(.opacity.animation(.easeInOut(duration: 0.2)))
            } else if isLoading {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
        )
        .task(id: "\(thumbnailURL ?? "")|\(localFileURL?.path ?? "")|\(videoURL ?? "")") {
            isLoading = true
            let loaded = await WallpaperThumbnailService.thumbnail(
                thumbnailURL: thumbnailURL,
                videoURL: videoURL,
                localFileURL: localFileURL
            )
            if !Task.isCancelled {
                image = loaded
                isLoading = false
            }
        }
    }
}

/// Pure AVFoundation inline video preview (avoids macOS 27 `_AVKit_SwiftUI` metadata crash).
struct InlineVideoPreviewRepresentable: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> VideoWallpaperView {
        let view = VideoWallpaperView(frame: .zero)
        view.load(url: url, playbackRate: 1.0, scaling: .fill, paused: false)
        return view
    }

    func updateNSView(_ nsView: VideoWallpaperView, context: Context) {
        nsView.load(url: url, playbackRate: 1.0, scaling: .fill, paused: false)
    }

    static func dismantleNSView(_ nsView: VideoWallpaperView, coordinator: ()) {
        nsView.stop()
    }
}

enum WallpaperDetailTarget: Identifiable {
    case catalog(CatalogWallpaperItem)
    case library(WallpaperItem)

    var id: String {
        switch self {
        case .catalog(let item): return "cat-\(item.id)"
        case .library(let item): return "lib-\(item.id)"
        }
    }
}

struct WallpaperDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable private var engine = WallpaperEngine.shared

    let target: WallpaperDetailTarget
    @State private var isPlayingPreview = false
    @State private var resolvedPreviewURL: URL?
    @State private var isResolvingPreview = false
    @State private var copiedAddress = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                HubIcon(systemName: "sparkles.tv", tint: .indigo, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titleText)
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                    Text(subtitleText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    engine.toggleHidden(itemIdentifier)
                } label: {
                    let hidden = engine.isHidden(itemIdentifier)
                    Label(
                        hidden ? localized("Unhide") : localized("Hide"),
                        systemImage: hidden ? "eye" : "eye.slash"
                    )
                    .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    isPlayingPreview = false
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            // Large 16:9 Preview Area (Thumbnail or Native AVPlayerLayer Live Preview)
            ZStack {
                if isPlayingPreview, let url = resolvedPreviewURL {
                    InlineVideoPreviewRepresentable(url: url)
                        .frame(height: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
                        )
                } else {
                    WallpaperThumbnailView(
                        thumbnailURL: thumbnailURL,
                        videoURL: remoteVideoURL,
                        localFileURL: localFileURL,
                        fallbackSymbol: "film",
                        height: 300
                    )
                    .overlay {
                        if hasPreviewSource {
                            Button {
                                startLivePreview()
                            } label: {
                                HStack(spacing: 6) {
                                    if isResolvingPreview {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: "play.fill")
                                    }
                                    Text(localized("Live Preview"))
                                }
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(.black.opacity(0.45), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular, in: Capsule())
                            .disabled(isResolvingPreview)
                        }
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                if isPlayingPreview {
                    Button {
                        isPlayingPreview = false
                    } label: {
                        Label(localized("Stop Preview"), systemImage: "stop.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.45), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular, in: Capsule())
                    .padding(10)
                }
            }

            // Technical Metadata Card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    StatusBadge(categoryText, icon: "tag", color: .indigo)
                    if let res = resolutionText {
                        StatusBadge(res, icon: "aspectratio", color: .blue)
                    }
                    if let codec = codecText {
                        StatusBadge(codec, icon: "cpu", color: isOptimized ? .green : .secondary)
                    }
                    if let sizeOrDuration = secondaryMetricText {
                        StatusBadge(sizeOrDuration, icon: "info.circle", color: .teal)
                    }
                    Spacer()
                }

                if let address = copyableAddress {
                    Divider()
                    HStack(spacing: 8) {
                        Text(address)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(address, forType: .string)
                            copiedAddress = true
                        } label: {
                            Label(
                                copiedAddress ? localized("Copied") : localized("Copy Link"),
                                systemImage: copiedAddress ? "checkmark" : "doc.on.doc"
                            )
                            .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .hubCard()

            actionFooter
        }
        .padding(20)
        .frame(width: 620)
        .onDisappear {
            isPlayingPreview = false
        }
    }

    @ViewBuilder
    private var actionFooter: some View {
        switch target {
        case .catalog(let item):
            let isDownloading = engine.activeDownloadIDs.contains(item.id)
            HStack(spacing: 10) {
                Button(localized("Close")) {
                    isPlayingPreview = false
                    dismiss()
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    engine.downloadCatalogItem(item, applyImmediately: false)
                } label: {
                    Label(localized("Download to Library"), systemImage: "arrow.down.to.line")
                }
                .buttonStyle(.bordered)
                .disabled(isDownloading)

                if engine.connectedDisplays.count > 1 {
                    Menu(localized("Apply to Display")) {
                        Button(localized("All Displays")) {
                            engine.downloadCatalogItem(item, applyImmediately: true, targetDisplayID: nil)
                            isPlayingPreview = false
                            dismiss()
                        }
                        Divider()
                        ForEach(engine.connectedDisplays) { display in
                            Button(display.name) {
                                engine.downloadCatalogItem(item, applyImmediately: true, targetDisplayID: display.id)
                                isPlayingPreview = false
                                dismiss()
                            }
                        }
                    }
                    .menuStyle(.borderedButton)
                    .disabled(isDownloading)
                }

                Button {
                    engine.downloadCatalogItem(
                        item,
                        applyImmediately: true,
                        targetDisplayID: engine.selectedTargetDisplayID
                    )
                    isPlayingPreview = false
                    dismiss()
                } label: {
                    if isDownloading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(localized("Download & Apply"), systemImage: "arrow.down.circle.fill")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isDownloading)
            }

        case .library(let item):
            let isOptimizing = engine.optimizingItemIDs.contains(item.id)
            HStack(spacing: 10) {
                Button(localized("Close")) {
                    isPlayingPreview = false
                    dismiss()
                }
                .buttonStyle(.bordered)

                if let fileURL = item.fileURL, item.fileExists {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                    } label: {
                        Label(localized("Reveal in Finder"), systemImage: "folder")
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()

                if item.kind.isVideo && !item.isOptimizedForBattery {
                    Button {
                        engine.optimizeItemForBattery(item)
                    } label: {
                        if isOptimizing {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(localized("Optimize HEVC"), systemImage: "bolt.shield")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isOptimizing)
                }

                if engine.connectedDisplays.count > 1 {
                    Menu(localized("Apply to Display")) {
                        Button(localized("All Displays")) {
                            engine.assignWallpaper(item, toDisplayID: nil)
                            dismiss()
                        }
                        Divider()
                        ForEach(engine.connectedDisplays) { display in
                            Button(display.name) {
                                engine.assignWallpaper(item, toDisplayID: display.id)
                                dismiss()
                            }
                        }
                    }
                    .menuStyle(.borderedButton)
                }

                Button {
                    engine.assignWallpaper(item, toDisplayID: engine.selectedTargetDisplayID)
                    isPlayingPreview = false
                    dismiss()
                } label: {
                    Label(localized("Apply Wallpaper"), systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var titleText: String {
        switch target {
        case .catalog(let item): return item.title
        case .library(let item): return item.title
        }
    }

    private var subtitleText: String {
        switch target {
        case .catalog(let item): return "\(item.sourceName) · \(item.subtitle)"
        case .library(let item): return item.subtitle.isEmpty ? item.category : item.subtitle
        }
    }

    private var categoryText: String {
        switch target {
        case .catalog(let item): return item.category
        case .library(let item): return item.category
        }
    }

    private var resolutionText: String? {
        switch target {
        case .catalog(let item): return item.resolutionLabel
        case .library(let item): return item.resolutionLabel
        }
    }

    private var codecText: String? {
        switch target {
        case .catalog(let item): return item.codecLabel
        case .library(let item): return item.codecLabel
        }
    }

    private var isOptimized: Bool {
        switch target {
        case .catalog(let item): return item.codecLabel?.uppercased() == "HEVC"
        case .library(let item): return item.isOptimizedForBattery
        }
    }

    private var secondaryMetricText: String? {
        switch target {
        case .catalog(let item):
            if let dur = item.durationSeconds, dur > 0 {
                return "\(Int(dur.rounded()))s"
            }
            return nil
        case .library(let item):
            if let bytes = item.fileSizeBytes, bytes > 0 {
                return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            }
            return nil
        }
    }

    private var thumbnailURL: String? {
        switch target {
        case .catalog(let item): return item.thumbnailURL
        case .library(let item): return item.thumbnailURL
        }
    }

    private var remoteVideoURL: String? {
        switch target {
        case .catalog(let item): return item.videoURL
        case .library(let item): return item.remoteURL
        }
    }

    private var localFileURL: URL? {
        switch target {
        case .catalog: return nil
        case .library(let item): return item.fileURL
        }
    }

    private var itemIdentifier: String {
        switch target {
        case .catalog(let item): return item.id
        case .library(let item): return item.id
        }
    }

    private var hasPreviewSource: Bool {
        if let localFileURL, FileManager.default.fileExists(atPath: localFileURL.path) {
            return true
        }
        return remoteVideoURL != nil
    }

    private func startLivePreview() {
        if let localFileURL, FileManager.default.fileExists(atPath: localFileURL.path) {
            resolvedPreviewURL = localFileURL
            isPlayingPreview = true
            return
        }
        guard let raw = remoteVideoURL else { return }
        isResolvingPreview = true
        Task {
            defer { isResolvingPreview = false }
            if let direct = try? await WallpaperCatalogService.resolveDirectVideoURL(from: raw) {
                resolvedPreviewURL = direct
                isPlayingPreview = true
            }
        }
    }

    private var copyableAddress: String? {
        switch target {
        case .catalog(let item): return item.videoURL
        case .library(let item): return item.filePath ?? item.remoteURL
        }
    }
}
