import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared Reusable UI Components

private struct ShowHiddenFilterToggle: View {
    let hiddenCount: Int
    @Binding var showHidden: Bool

    var body: some View {
        if hiddenCount > 0 {
            Toggle(isOn: $showHidden) {
                Label(
                    String(format: localized("Show Hidden (%d)"), hiddenCount),
                    systemImage: showHidden ? "eye" : "eye.slash"
                )
            }
            .toggleStyle(.button)
            .controlSize(.regular)
        }
    }
}

private struct DisplayAssignMenuButton: View {
    let displays: [ConnectedDisplayInfo]
    let disabled: Bool
    let onSelect: (String?) -> Void

    var body: some View {
        if displays.count > 1 {
            Menu {
                Button {
                    onSelect(nil)
                } label: {
                    Label(localized("All Displays"), systemImage: "rectangle.on.rectangle")
                }
                Divider()
                ForEach(displays) { display in
                    Button {
                        onSelect(display.id)
                    } label: {
                        Label(
                            "\(display.name) (\(display.resolutionText))",
                            systemImage: display.isMain ? "laptopcomputer" : "display"
                        )
                    }
                }
            } label: {
                Image(systemName: "display")
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize()
            .help(localized("Apply to specific display"))
            .disabled(disabled)
        }
    }
}

private struct ActiveDisplayBadge: View {
    let itemID: String
    let engine: WallpaperEngine

    var body: some View {
        let displays = engine.displaysUsingWallpaper(itemID)
        if !displays.isEmpty {
            let label: String = {
                if engine.connectedDisplays.count <= 1 || displays.count == engine.connectedDisplays.count {
                    return localized("Active")
                }
                if displays.count == 1, let only = displays.first {
                    return only.name
                }
                return "\(displays.count) \(localized("Displays"))"
            }()
            StatusBadge(label, icon: "checkmark.circle.fill", color: .green)
        }
    }
}

private struct ShaderPresetPreview: View {
    let preset: MetalShaderPresetID
    let palette: MetalShaderPalette

    var body: some View {
        let (cA, cB, cC) = palette.colors
        let colA = Color(red: Double(cA.x), green: Double(cA.y), blue: Double(cA.z))
        let colB = Color(red: Double(cB.x), green: Double(cB.y), blue: Double(cB.z))
        let colC = Color(red: Double(cC.x), green: Double(cC.y), blue: Double(cC.z))

        ZStack {
            switch preset {
            case .liquidAurora:
                LinearGradient(colors: [colA, colB.opacity(0.9), colC], startPoint: .bottomLeading, endPoint: .topTrailing)
                Ellipse()
                    .fill(colC.opacity(0.42))
                    .blur(radius: 18)
                    .offset(x: -24, y: -12)
            case .prismGlass:
                RadialGradient(colors: [colC, colB, colA], center: .center, startRadius: 6, endRadius: 110)
                Circle()
                    .strokeBorder(.white.opacity(0.28), lineWidth: 1.5)
                    .padding(14)
            case .deepSpaceNebula:
                LinearGradient(colors: [colA.opacity(0.95), colB.opacity(0.55), colA], startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [colC.opacity(0.55), .clear], center: .topTrailing, startRadius: 4, endRadius: 95)
                Image(systemName: "sparkles")
                    .font(.system(size: 20, weight: .ultraLight))
                    .foregroundStyle(.white.opacity(0.55))
            case .meshGradient:
                LinearGradient(colors: [colA, colB, colC], startPoint: .leading, endPoint: .trailing)
                RadialGradient(colors: [colC.opacity(0.7), .clear], center: .bottomLeading, startRadius: 8, endRadius: 90)
                RadialGradient(colors: [colB.opacity(0.65), .clear], center: .topTrailing, startRadius: 8, endRadius: 90)
            case .obsidianFlow:
                LinearGradient(
                    colors: [Color(white: 0.04), colB.opacity(0.45), Color(white: 0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                LinearGradient(
                    colors: [.clear, colC.opacity(0.32), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .rotationEffect(.degrees(-18))
            }
        }
        .frame(height: 98)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
        )
    }
}

// MARK: - 1. Library Tab (Local + Apple Aerials + Manual URL + Thumbnails + Detail Sheet)

struct WallpaperLibraryTab: View {
    @Bindable private var engine = WallpaperEngine.shared
    @State private var manualURLText = ""
    @State private var manualTitleText = ""
    @State private var showManualURLSection = false
    @State private var itemPendingDelete: WallpaperItem?
    @State private var detailTarget: WallpaperDetailTarget?
    @State private var showClearCacheConfirm = false
    @State private var isDropTargeted = false
    @State private var showHidden = false

    private let columns = [GridItem(.adaptive(minimum: 240, maximum: 320), spacing: 14)]

    private var visibleLibraryItems: [WallpaperItem] {
        engine.libraryItems.filter { showHidden || !engine.isHidden($0.id) }
    }

    private var hiddenLibraryCount: Int {
        engine.libraryItems.filter { engine.isHidden($0.id) }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            importToolbarCard

            HubAccordionSection(
                title: localized("Add Video by Direct URL"),
                subtitle: localized("Download any direct MP4 or MOV video link straight into your library"),
                systemImage: "link.badge.plus",
                tint: .blue,
                isExpanded: $showManualURLSection
            ) {
                HStack(spacing: 10) {
                    TextField(localized("Title (optional)"), text: $manualTitleText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 170)
                    TextField("https://example.com/loop.mp4", text: $manualURLText)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        let url = manualURLText
                        let title = manualTitleText
                        manualURLText = ""
                        manualTitleText = ""
                        engine.importFromDirectURL(url, title: title)
                    } label: {
                        Label(localized("Download"), systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(manualURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if visibleLibraryItems.isEmpty {
                emptyLibraryCard
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(visibleLibraryItems) { item in
                        libraryCard(for: item)
                    }
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .sheet(item: $detailTarget) { target in
            WallpaperDetailSheet(target: target)
        }
        .alert(
            localized("Remove Wallpaper"),
            isPresented: Binding(
                get: { itemPendingDelete != nil },
                set: { if !$0 { itemPendingDelete = nil } }
            ),
            presenting: itemPendingDelete
        ) { item in
            Button(localized("Remove from Library Only")) {
                engine.removeLibraryItem(item, moveFileToTrash: false)
            }
            if item.kind != .appleAerial {
                Button(localized("Move File to Trash"), role: .destructive) {
                    engine.removeLibraryItem(item, moveFileToTrash: true)
                }
            }
            Button(localized("Cancel"), role: .cancel) {}
        } message: { item in
            let sizeText = item.fileSizeBytes.map { $0.formatted(.byteCount(style: .file)) } ?? "—"
            Text("\(item.filePath ?? item.title)\n(\(sizeText))")
        }
        .alert(localized("Clear Downloaded Cache"), isPresented: $showClearCacheConfirm) {
            Button(localized("Move Cache to Trash"), role: .destructive) {
                engine.clearDownloadCache()
            }
            Button(localized("Cancel"), role: .cancel) {}
        } message: {
            let size = engine.cachedDiskUsageBytes.formatted(.byteCount(style: .file))
            Text(String(format: localized("This will move %@ of downloaded and optimized wallpapers to the macOS Trash."), size))
        }
    }

    private var importToolbarCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    pickLocalVideoFiles()
                } label: {
                    Label(localized("Add Video Files"), systemImage: "plus.rectangle.on.folder")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    pickWatchedFolder()
                } label: {
                    Label(localized("Link Folder"), systemImage: "folder.badge.plus")
                }
                .buttonStyle(.bordered)

                Button {
                    engine.scanOfflineSources()
                } label: {
                    Label(localized("Rescan Local & Aerials"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)

                Spacer()

                ShowHiddenFilterToggle(hiddenCount: hiddenLibraryCount, showHidden: $showHidden)

                if engine.cachedDiskUsageBytes > 0 {
                    Button(role: .destructive) {
                        showClearCacheConfirm = true
                    } label: {
                        let size = engine.cachedDiskUsageBytes.formatted(.byteCount(style: .file))
                        Label("\(localized("Clear Cache")) (\(size))", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }
            }

            if let folder = engine.watchedFolderPath {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(.secondary)
                    Text("\(localized("Linked folder")): \(folder)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button(localized("Unlink")) {
                        engine.setWatchedFolder(nil)
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
        }
        .hubCard()
        .overlay(
            RoundedRectangle(cornerRadius: HubMetrics.cardCornerRadius, style: .continuous)
                .strokeBorder(isDropTargeted ? Color.accentColor : Color.clear, lineWidth: 2)
        )
    }

    private var emptyLibraryCard: some View {
        ContentUnavailableView {
            Label(localized("No Video Wallpapers Yet"), systemImage: "film.stack")
        } description: {
            Text(localized("Drag & drop MP4/MOV files here, download from the Online Catalog, or use the built-in Metal Shaders tab."))
        } actions: {
            Button {
                pickLocalVideoFiles()
            } label: {
                Label(localized("Add Video Files"), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .hubCard()
    }

    private func libraryCard(for item: WallpaperItem) -> some View {
        let isActive = engine.isWallpaperActive(item.id)
        let isOptimizing = engine.optimizingItemIDs.contains(item.id)

        return VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                WallpaperThumbnailView(
                    thumbnailURL: item.thumbnailURL,
                    videoURL: item.remoteURL,
                    localFileURL: item.fileURL,
                    fallbackSymbol: "film",
                    height: 124
                )

                ActiveDisplayBadge(itemID: item.id, engine: engine)
                    .padding(8)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                detailTarget = .library(item)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(item.subtitle.isEmpty ? item.category : item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                if let codec = item.codecLabel {
                    StatusBadge(codec, color: item.isOptimizedForBattery ? .green : .secondary)
                }
                if let res = item.resolutionLabel {
                    StatusBadge(res, color: .blue)
                }
                if let bytes = item.fileSizeBytes, bytes > 0 {
                    Text(bytes.formatted(.byteCount(style: .file)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 6) {
                Button {
                    engine.assignWallpaper(item, toDisplayID: engine.selectedTargetDisplayID)
                } label: {
                    Text(localized("Apply"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                DisplayAssignMenuButton(displays: engine.connectedDisplays, disabled: false) { displayID in
                    engine.assignWallpaper(item, toDisplayID: displayID)
                }

                Button {
                    detailTarget = .library(item)
                } label: {
                    Image(systemName: "info.circle")
                }
                .help(localized("Inspect details and preview"))
                .buttonStyle(.bordered)
                .controlSize(.small)

                if item.kind.isVideo && !item.isOptimizedForBattery {
                    Button {
                        engine.optimizeItemForBattery(item)
                    } label: {
                        if isOptimizing {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "bolt.shield")
                        }
                    }
                    .help(localized("Optimize to HEVC (no audio) for lower battery usage"))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isOptimizing)
                }

                Button {
                    engine.toggleHidden(item.id)
                } label: {
                    Image(systemName: engine.isHidden(item.id) ? "eye" : "eye.slash")
                }
                .help(engine.isHidden(item.id) ? localized("Unhide") : localized("Hide"))
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(role: .destructive) {
                    itemPendingDelete = item
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .hubCard(isInteractive: true)
        .overlay(
            RoundedRectangle(cornerRadius: HubMetrics.cardCornerRadius, style: .continuous)
                .strokeBorder(isActive ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
    }

    private func pickLocalVideoFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .movie]
        if panel.runModal() == .OK {
            engine.importLocalFiles(panel.urls)
        }
    }

    private func pickWatchedFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            engine.setWatchedFolder(url)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            accepted = true
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    engine.importLocalFiles([url])
                }
            }
        }
        return accepted
    }
}

// MARK: - 2. Online Catalog Tab (24-Item Pagination + Instant Category/Search + Multi-Monitor)

struct WallpaperCatalogTab: View {
    @Bindable private var engine = WallpaperEngine.shared
    @State private var selectedSourceID: String = "all"
    @State private var selectedCategory: String = "all"
    @State private var searchQuery: String = ""
    @State private var currentPage: Int = 1
    @State private var detailTarget: WallpaperDetailTarget?
    @State private var showHidden = false

    var onPageChanged: (() -> Void)? = nil

    private let columns = [GridItem(.adaptive(minimum: 250, maximum: 320), spacing: 14)]

    private var onlineSources: [WallpaperSource] {
        engine.sources.filter { $0.isEnabled && $0.kind.isOnline }
    }

    private var availableCategories: [String] {
        let unique = Set(engine.catalogItems.map(\.category).filter { !$0.isEmpty })
        return unique.sorted()
    }

    private var filteredCatalogItems: [CatalogWallpaperItem] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = trimmed.isEmpty ? [] : trimmed.lowercased().split(separator: " ").map(String.init)

        return engine.catalogItems.filter { item in
            if !showHidden && engine.isHidden(item.id) {
                return false
            }
            if selectedCategory != "all" && item.category != selectedCategory {
                return false
            }
            if !terms.isEmpty {
                let haystack = "\(item.title) \(item.subtitle) \(item.category) \(item.sourceName)".lowercased()
                if !terms.allSatisfy({ haystack.contains($0) }) {
                    return false
                }
            }
            return true
        }
    }

    private var catalogPage: WallpaperCatalogPage<CatalogWallpaperItem> {
        WallpaperCatalogPage(
            allItems: filteredCatalogItems,
            page: currentPage,
            pageSize: WallpaperCatalogPage<CatalogWallpaperItem>.defaultPageSize
        )
    }

    private var hiddenCatalogCount: Int {
        engine.catalogItems.filter { engine.isHidden($0.id) }.count
    }

    var body: some View {
        let page = catalogPage

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Picker(localized("Source"), selection: $selectedSourceID) {
                        Text(localized("All Enabled Online Sources")).tag("all")
                        ForEach(onlineSources) { source in
                            Text(source.name).tag(source.id)
                        }
                    }
                    .frame(width: 230)

                    TextField(localized("Search online catalog (e.g. ocean, space, aurora)..."), text: $searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { triggerFetch() }

                    Button {
                        triggerFetch()
                    } label: {
                        if engine.isFetchingCatalog {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(localized("Fetch Catalog"), systemImage: "arrow.down.circle")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(engine.isFetchingCatalog)

                    ShowHiddenFilterToggle(hiddenCount: hiddenCatalogCount, showHidden: $showHidden)
                }

                if availableCategories.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            categoryChip(id: "all", title: localized("All"))
                            ForEach(availableCategories, id: \.self) { category in
                                categoryChip(id: category, title: category)
                            }
                        }
                    }
                }
            }
            .hubCard()

            if page.totalItems == 0 && !engine.isFetchingCatalog {
                ContentUnavailableView {
                    Label(localized("On-Demand Online Catalog"), systemImage: "globe")
                } description: {
                    Text(localized("MonoHub never connects automatically in the background. Click Fetch Catalog to browse Aerial Community, Lucid Curated, Internet Archive (Pixel & Retro), or your custom JSON sources."))
                } actions: {
                    Button {
                        triggerFetch()
                    } label: {
                        Label(localized("Fetch Catalog"), systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .hubCard()
            } else {
                HStack {
                    Text(
                        String(
                            format: localized("Showing %d–%d of %d wallpapers"),
                            page.startIndex,
                            page.endIndex,
                            page.totalItems
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    if page.totalPages > 1 {
                        Text(
                            String(
                                format: localized("Page %d of %d"),
                                page.currentPage,
                                page.totalPages
                            )
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 4)

                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(page.items) { item in
                        catalogCard(item)
                    }
                }

                if page.totalPages > 1 {
                    paginationBar(for: page)
                }
            }
        }
        .onChange(of: selectedCategory) { _, _ in currentPage = 1 }
        .onChange(of: searchQuery) { _, _ in currentPage = 1 }
        .onChange(of: showHidden) { _, _ in currentPage = 1 }
        .onChange(of: engine.catalogItems.count) { _, _ in
            currentPage = 1
            if selectedCategory != "all" && !availableCategories.contains(selectedCategory) {
                selectedCategory = "all"
            }
        }
        .sheet(item: $detailTarget) { target in
            WallpaperDetailSheet(target: target)
        }
    }

    private func categoryChip(id: String, title: String) -> some View {
        let isSelected = selectedCategory == id
        return Button {
            withAnimation(.snappy(duration: 0.16)) {
                selectedCategory = id
            }
        } label: {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12),
                    in: Capsule()
                )
                .overlay(
                    Capsule().strokeBorder(
                        isSelected ? Color.accentColor.opacity(0.45) : Color.clear,
                        lineWidth: 0.75
                    )
                )
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    private func paginationBar(for page: WallpaperCatalogPage<CatalogWallpaperItem>) -> some View {
        HStack(spacing: 6) {
            Button {
                goToPage(page.currentPage - 1)
            } label: {
                Label(localized("Previous"), systemImage: "chevron.left")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!page.hasPrevious)

            Spacer()

            HStack(spacing: 4) {
                ForEach(Array(page.visiblePageTokens.enumerated()), id: \.offset) { _, token in
                    if let pageNumber = token {
                        let isCurrent = pageNumber == page.currentPage
                        Button {
                            goToPage(pageNumber)
                        } label: {
                            Text("\(pageNumber)")
                                .font(.caption.monospacedDigit().weight(isCurrent ? .bold : .medium))
                                .frame(minWidth: 26, minHeight: 24)
                                .background(
                                    isCurrent ? Color.accentColor.opacity(0.22) : Color.clear,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        isCurrent ? Color.accentColor.opacity(0.55) : Color.clear,
                                        lineWidth: 0.75
                                    )
                                )
                                .foregroundStyle(isCurrent ? Color.primary : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                    }
                }
            }

            Spacer()

            Button {
                goToPage(page.currentPage + 1)
            } label: {
                HStack(spacing: 4) {
                    Text(localized("Next"))
                    Image(systemName: "chevron.right")
                }
                .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!page.hasNext)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: Capsule())
    }

    private func goToPage(_ target: Int) {
        let clamped = max(1, min(target, catalogPage.totalPages))
        guard clamped != currentPage else { return }
        currentPage = clamped
        onPageChanged?()
    }

    private func triggerFetch() {
        currentPage = 1
        selectedCategory = "all"
        let sourceParam: String? = (selectedSourceID == "all") ? nil : selectedSourceID
        engine.fetchCatalog(sourceID: sourceParam, searchQuery: searchQuery)
    }

    private func catalogCard(_ item: CatalogWallpaperItem) -> some View {
        let isDownloading = engine.activeDownloadIDs.contains(item.id)

        return VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                WallpaperThumbnailView(
                    thumbnailURL: item.thumbnailURL,
                    videoURL: item.videoURL,
                    localFileURL: nil,
                    fallbackSymbol: "globe",
                    height: 142
                )

                LinearGradient(
                    colors: [.clear, .black.opacity(0.65)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .allowsHitTesting(false)

                HStack(spacing: 6) {
                    if let res = item.resolutionLabel {
                        thumbnailPill(res)
                    }
                    if let codec = item.codecLabel {
                        thumbnailPill(codec)
                    }
                    if let dur = item.durationSeconds, dur > 0 {
                        thumbnailPill("\(Int(dur.rounded()))s")
                    }
                }
                .padding(8)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                detailTarget = .catalog(item)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(1)
                Text("\(item.sourceName) · \(item.subtitle)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                Button {
                    engine.downloadCatalogItem(
                        item,
                        applyImmediately: true,
                        targetDisplayID: engine.selectedTargetDisplayID
                    )
                } label: {
                    if isDownloading {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(localized("Download & Apply"))
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isDownloading)

                DisplayAssignMenuButton(displays: engine.connectedDisplays, disabled: isDownloading) { displayID in
                    engine.downloadCatalogItem(item, applyImmediately: true, targetDisplayID: displayID)
                }

                Button {
                    detailTarget = .catalog(item)
                } label: {
                    Image(systemName: "eye")
                }
                .help(localized("Inspect details and preview"))
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    engine.toggleHidden(item.id)
                } label: {
                    Image(systemName: engine.isHidden(item.id) ? "eye" : "eye.slash")
                }
                .help(engine.isHidden(item.id) ? localized("Unhide") : localized("Hide"))
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    engine.downloadCatalogItem(item, applyImmediately: false)
                } label: {
                    Image(systemName: "arrow.down.to.line")
                }
                .help(localized("Download to Library"))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isDownloading)
            }
        }
        .hubCard(isInteractive: true)
    }

    private func thumbnailPill(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.black.opacity(0.55), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
    }
}

// MARK: - 3. Metal Shaders Tab (With Explicit Enable/Disable Toggle)

struct WallpaperShadersTab: View {
    @Bindable private var engine = WallpaperEngine.shared
    private let columns = [GridItem(.adaptive(minimum: 230, maximum: 300), spacing: 14)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HubToggleRow(
                    title: localized("Enable Procedural Metal Shaders"),
                    subtitle: localized("Disable completely to free Metal GPU pipelines and use only video wallpapers"),
                    isOn: $engine.metalShadersEnabled
                )

                if engine.metalShadersEnabled {
                    Divider()

                    HStack(spacing: 16) {
                        Picker(localized("Palette"), selection: $engine.shaderConfig.palette) {
                            ForEach(MetalShaderPalette.allCases) { p in
                                Text(p.title).tag(p)
                            }
                        }
                        .frame(maxWidth: 190)

                        Picker(localized("FPS Cap"), selection: $engine.shaderConfig.fpsCap) {
                            Text("15 fps (Eco)").tag(15)
                            Text("24 fps (Balanced)").tag(24)
                            Text("30 fps").tag(30)
                            Text("60 fps").tag(60)
                        }
                        .frame(maxWidth: 190)

                        Picker(localized("Render Scale"), selection: $engine.shaderConfig.renderScale) {
                            Text("0.5× (Ultra Low GPU)").tag(0.5)
                            Text("0.75× (Balanced)").tag(0.75)
                            Text("1.0× (Native)").tag(1.0)
                        }
                        .frame(maxWidth: 210)

                        Spacer()
                    }

                    HubSliderRow(
                        title: localized("Animation Speed"),
                        subtitle: localized("Lower speeds look calmer and work smoothly even at 15–24 fps"),
                        value: $engine.shaderConfig.speed,
                        range: 0.2...2.0,
                        step: 0.05
                    ) { val in
                        String(format: "%.2f×", val)
                    }
                }
            }
            .hubCard()

            if !engine.metalShadersEnabled {
                ContentUnavailableView {
                    Label(localized("Metal Shaders Disabled"), systemImage: "sparkles.rectangle.stack")
                } description: {
                    Text(localized("Procedural Metal shaders are turned off and allocate zero GPU resources. Enable them above to preview and apply live shaders."))
                } actions: {
                    Button(localized("Enable Procedural Metal Shaders")) {
                        engine.metalShadersEnabled = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .hubCard()
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(MetalShaderPresetID.allCases) { preset in
                        shaderCard(preset)
                    }
                }
            }
        }
    }

    private func shaderCard(_ preset: MetalShaderPresetID) -> some View {
        let item = preset.toWallpaperItem()
        let isActive = engine.isWallpaperActive(item.id)

        return VStack(alignment: .leading, spacing: 10) {
            ShaderPresetPreview(preset: preset, palette: engine.shaderConfig.palette)
                .overlay(alignment: .topTrailing) {
                    ActiveDisplayBadge(itemID: item.id, engine: engine)
                        .padding(8)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(preset.title)
                    .font(.headline)
                Text(preset.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 6) {
                Button {
                    engine.assignWallpaper(item, toDisplayID: engine.selectedTargetDisplayID)
                } label: {
                    Text(localized("Apply Shader"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                DisplayAssignMenuButton(displays: engine.connectedDisplays, disabled: false) { displayID in
                    engine.assignWallpaper(item, toDisplayID: displayID)
                }
            }
        }
        .hubCard(isInteractive: true)
        .overlay(
            RoundedRectangle(cornerRadius: HubMetrics.cardCornerRadius, style: .continuous)
                .strokeBorder(isActive ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
    }
}

// MARK: - 4. Editable Sources Tab

struct WallpaperSourcesTab: View {
    @Bindable private var engine = WallpaperEngine.shared
    @State private var editingSource: WallpaperSource?
    @State private var isCreatingNewSource = false
    @State private var sourcePendingDelete: WallpaperSource?
    @State private var showResetConfirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HubSettingRowLabel(
                    title: localized("Wallpaper Sources"),
                    subtitle: localized("Edit built-in feeds, configure Keychain API keys, or add your own JSON sources."),
                    systemImage: "server.rack",
                    tint: .indigo
                )
                Spacer()
                Button(localized("Reset Defaults")) {
                    showResetConfirm = true
                }
                .buttonStyle(.bordered)

                Button {
                    isCreatingNewSource = true
                } label: {
                    Label(localized("Add Source"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .hubCard()

            VStack(spacing: 10) {
                ForEach(engine.sources) { source in
                    sourceRow(source)
                }
            }
        }
        .sheet(isPresented: $isCreatingNewSource) {
            SourceEditorSheet(existingSource: nil) { newSource, apiKey in
                engine.upsertSource(newSource, apiKey: apiKey)
            }
        }
        .sheet(item: $editingSource) { source in
            SourceEditorSheet(existingSource: source) { updated, apiKey in
                engine.upsertSource(updated, apiKey: apiKey)
            }
        }
        .alert(
            localized("Delete Source"),
            isPresented: Binding(
                get: { sourcePendingDelete != nil },
                set: { if !$0 { sourcePendingDelete = nil } }
            ),
            presenting: sourcePendingDelete
        ) { source in
            Button(localized("Delete"), role: .destructive) {
                engine.deleteSource(source)
            }
            Button(localized("Cancel"), role: .cancel) {}
        } message: { source in
            Text(String(format: localized("Remove source %@ and any stored Keychain API key?"), source.name))
        }
        .alert(localized("Reset Built-In Sources"), isPresented: $showResetConfirm) {
            Button(localized("Reset"), role: .destructive) {
                engine.resetBuiltInSources()
            }
            Button(localized("Cancel"), role: .cancel) {}
        } message: {
            Text(localized("Restores all built-in wallpaper sources to their default URLs while keeping your custom sources."))
        }
    }

    private func sourceRow(_ source: WallpaperSource) -> some View {
        let hasKey = engine.hasAPIKey(forSourceID: source.id)

        return HStack(alignment: .center, spacing: 12) {
            Toggle("", isOn: Binding(
                get: { source.isEnabled },
                set: { engine.toggleSource(source.id, enabled: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(source.name)
                        .font(.subheadline.weight(.semibold))
                    StatusBadge(source.kind.displayName, color: .secondary)
                    if source.requiresAPIKey {
                        StatusBadge(
                            hasKey ? localized("Keychain Ready") : localized("API Key Needed"),
                            icon: hasKey ? "key.fill" : "exclamationmark.triangle",
                            color: hasKey ? .green : .orange
                        )
                    }
                }
                Text(source.endpointURL)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !source.notes.isEmpty {
                    Text(source.notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button(localized("Edit")) {
                editingSource = source
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(role: .destructive) {
                sourcePendingDelete = source
            } label: {
                Image(systemName: "trash")
            }
            .help(localized("Delete Source"))
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .hubCard()
    }
}

// MARK: - 5. Power, Displays & Customization Tab

struct WallpaperPowerTab: View {
    @Bindable private var engine = WallpaperEngine.shared
    @State private var displaysExpanded = true
    @State private var engineExpanded = true
    @State private var smartPauseExpanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HubAccordionSection(
                title: localized("Connected Displays"),
                subtitle: localized("Assign different animated wallpapers or static macOS wallpaper per screen"),
                badgeText: "\(engine.connectedDisplays.count)",
                badgeColor: .blue,
                systemImage: "display.2",
                tint: .blue,
                isExpanded: $displaysExpanded
            ) {
                if engine.connectedDisplays.count > 1 && !engine.displayAssignments.isEmpty {
                    HStack {
                        Text(localized("Per-display overrides active"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            if let main = engine.connectedDisplays.first(where: \.isMain) ?? engine.connectedDisplays.first {
                                let mainID = engine.effectiveWallpaperID(for: main.id)
                                if mainID == WallpaperEngine.noneWallpaperID {
                                    engine.clearWallpaper(forDisplayID: nil)
                                } else if let item = engine.wallpaper(for: mainID) {
                                    engine.assignWallpaper(item, toDisplayID: nil)
                                }
                            }
                        } label: {
                            Label(localized("Sync All to Main Display"), systemImage: "rectangle.on.rectangle")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.bottom, 4)
                }

                ForEach(engine.connectedDisplays) { display in
                    let decision = engine.displayDecisions[display.id]
                    let selectedID = engine.effectiveWallpaperID(for: display.id)

                    HStack(spacing: 12) {
                        HubIcon(
                            systemName: display.isMain ? "laptopcomputer" : "display",
                            tint: display.isMain ? .indigo : .blue,
                            size: 30
                        )

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(display.name)
                                    .font(.subheadline.weight(.semibold))
                                Text(display.resolutionText)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                if display.isMain {
                                    StatusBadge(localized("Main"), color: .indigo)
                                }
                            }
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(decision?.shouldPlay == true ? Color.green : Color.orange)
                                    .frame(width: 6, height: 6)
                                Text(decision?.reason.label ?? localized("Idle"))
                                    .font(.caption)
                                    .foregroundStyle(decision?.shouldPlay == true ? .green : .orange)
                            }
                        }

                        Spacer()

                        Picker("", selection: Binding(
                            get: { selectedID },
                            set: { newID in
                                if newID == WallpaperEngine.noneWallpaperID {
                                    engine.clearWallpaper(forDisplayID: display.id)
                                } else if let item = engine.wallpaper(for: newID) {
                                    engine.assignWallpaper(item, toDisplayID: display.id)
                                }
                            }
                        )) {
                            Text(localized("None (macOS Static Wallpaper)")).tag(WallpaperEngine.noneWallpaperID)
                            Divider()
                            ForEach(engine.allSelectableWallpapers) { item in
                                Text(item.title).tag(item.id)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 240)

                        if selectedID != WallpaperEngine.noneWallpaperID {
                            Button {
                                engine.clearWallpaper(forDisplayID: display.id)
                            } label: {
                                Image(systemName: "xmark.circle")
                            }
                            .help(localized("Use static macOS wallpaper on this display"))
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            HubAccordionSection(
                title: localized("Rendering & Customization"),
                subtitle: localized("Control Metal shaders, video scaling, and playback speed"),
                badgeText: engine.metalShadersEnabled ? localized("Metal On") : localized("Video Only"),
                badgeColor: engine.metalShadersEnabled ? .indigo : .secondary,
                systemImage: "slider.horizontal.3",
                tint: .indigo,
                isExpanded: $engineExpanded
            ) {
                HubToggleRow(
                    title: localized("Enable Procedural Metal Shaders"),
                    subtitle: localized("Allow GPU-rendered Metal shaders alongside hardware-decoded videos"),
                    isOn: $engine.metalShadersEnabled
                )

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(localized("Video Scaling"))
                            .font(.system(size: 12.5))
                        Text(localized("Choose whether videos fill the entire screen or fit without cropping"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $engine.powerPolicy.videoScalingMode) {
                        ForEach(WallpaperScalingMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }

                HubSliderRow(
                    title: localized("Video Playback Speed"),
                    subtitle: localized("Slow down high-motion clips for a calmer desktop"),
                    value: $engine.powerPolicy.videoPlaybackRate,
                    range: 0.25...1.5,
                    step: 0.05
                ) { val in
                    String(format: "%.2f×", val)
                }
            }

            HubAccordionSection(
                title: localized("Smart Pause & Battery Efficiency"),
                subtitle: localized("Automatically pause playback to keep CPU, GPU, and battery usage near zero"),
                badgeText: engine.powerPolicy.pauseWhenOccluded ? localized("Active") : localized("Manual"),
                badgeColor: .green,
                systemImage: "bolt.batteryblock.fill",
                tint: .green,
                isExpanded: $smartPauseExpanded
            ) {
                HubToggleRow(
                    title: localized("Pause automatically when windows cover the desktop"),
                    subtitle: localized("Freezes the current frame at 0% decoding cost when apps cover your screen"),
                    isOn: $engine.powerPolicy.pauseWhenOccluded
                )

                HubToggleRow(
                    title: localized("Pause only the covered display (multi-monitor independent)"),
                    subtitle: localized("Keep uncovered secondary monitors animated while your main screen is maximized"),
                    isOn: $engine.powerPolicy.pauseOnlyOccludedDisplay
                )
                .disabled(!engine.powerPolicy.pauseWhenOccluded)

                HubToggleRow(
                    title: localized("Pause in macOS Low Power Mode"),
                    isOn: $engine.powerPolicy.pauseInLowPowerMode
                )

                HubToggleRow(
                    title: localized("Pause on screen lock and display sleep"),
                    isOn: $engine.powerPolicy.pauseOnScreenLockOrSleep
                )

                HubToggleRow(
                    title: localized("Pause under high thermal pressure"),
                    isOn: $engine.powerPolicy.pauseOnThermalPressure
                )

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(localized("On Battery Power"))
                            .font(.system(size: 12.5))
                        Text(localized("Behavior when your MacBook is unplugged from AC power"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $engine.powerPolicy.batteryBehavior) {
                        ForEach(BatteryPlaybackBehavior.allCases) { behavior in
                            Text(behavior.title).tag(behavior)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }

                if engine.powerPolicy.batteryBehavior == .pauseBelowThreshold {
                    HubSliderRow(
                        title: localized("Battery Pause Threshold"),
                        value: Binding(
                            get: { Double(engine.powerPolicy.batteryPauseThresholdPercent) },
                            set: { engine.powerPolicy.batteryPauseThresholdPercent = Int($0) }
                        ),
                        range: 10...80,
                        step: 5
                    ) { val in
                        "\(Int(val))%"
                    }
                }

                HubSliderRow(
                    title: localized("Occlusion Threshold"),
                    subtitle: localized("Percentage of the display covered by windows before auto-pausing"),
                    value: $engine.powerPolicy.occlusionCoverageThreshold,
                    range: 0.65...0.98,
                    step: 0.05
                ) { val in
                    "\(Int((val * 100).rounded()))%"
                }
                .disabled(!engine.powerPolicy.pauseWhenOccluded)
            }
        }
    }
}
