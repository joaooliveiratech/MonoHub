import AppKit
import SwiftUI

private enum DiskAnalysisMode: String, CaseIterable, Identifiable {
    case folders
    case largeFiles

    var id: String { rawValue }

    var title: String {
        switch self {
        case .folders: return localized("Folders")
        case .largeFiles: return localized("Large Files")
        }
    }
}

struct DiskAnalyzerView: View {
    @Bindable private var prefs = CleanupPreferences.shared
    @State private var mode: DiskAnalysisMode = .folders
    @State private var model = CleanupListModel<LargeFileItem> { items, options in
        await DiskAnalyzerEngine.shared.remove(files: items, options: options)
    }
    @State private var volumeStats: VolumeStats?
    @State private var folderEntries: [DiskFolderEntry] = []
    @State private var folderPhase: CleanupPhase = .idle
    @State private var folderProgress = ScanProgress(message: "")
    @State private var navigationStack: [URL] = []
    @State private var folderScanRequest: UUID? = UUID()
    @State private var pendingUninstallApp: AppItem?
    @State private var pendingUninstallRemnants: [RemnantItem] = []
    @State private var isLoadingUninstallRemnants = false
    @State private var isConfirmingUninstall = false
    @State private var pendingRemoveEntry: DiskFolderEntry?
    @State private var isConfirmingEntryRemoval = false
    @State private var isPerformingFolderAction = false
    @State private var folderActionResult: ExecutionResult?
    @State private var showsFolderActionResult = false
    @State private var scanRequest: UUID?
    @State private var searchText = ""
    @State private var typeFilter: LargeFileType?
    @State private var sortOrder = [KeyPathComparator(\LargeFileItem.size, order: .reverse)]
    @State private var highlightedRows = Set<UUID>()

    private static let thresholds: [(String, Double)] = [
        ("25 MB", 26_214_400),
        ("50 MB", 52_428_800),
        ("100 MB", 104_857_600),
        ("250 MB", 262_144_000),
        ("500 MB", 524_288_000),
        ("1 GB", 1_073_741_824)
    ]

    init() {}

    private var visibleItems: [LargeFileItem] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return model.items.filter { file in
            (typeFilter == nil || file.fileType == typeFilter)
                && (query.isEmpty
                    || file.name.localizedCaseInsensitiveContains(query)
                    || file.url.path.localizedCaseInsensitiveContains(query))
        }
    }

    private var visibleFolders: [DiskFolderEntry] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return folderEntries }
        return folderEntries.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.url.path.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let volumeStats {
                VolumeUsageCard(stats: volumeStats)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                Divider()
            }
            if mode == .folders {
                foldersContent
            } else {
                largeFilesContent
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $mode) {
                    ForEach(DiskAnalysisMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }
            if mode == .largeFiles {
                ToolbarItem {
                    Picker(localized("Minimum size"), selection: $prefs.largeFileThresholdBytes) {
                        ForEach(Self.thresholds, id: \.1) { title, value in
                            Text(localized("Above %@", title)).tag(value)
                        }
                    }
                    .pickerStyle(.menu)
                    .help(localized("Minimum size of listed files"))
                    .disabled(model.phase == .scanning)
                }
                if model.phase == .loaded && !model.items.isEmpty {
                    ToolbarItem {
                        Picker(localized("Type"), selection: $typeFilter) {
                            Text(localized("All types")).tag(LargeFileType?.none)
                            Divider()
                            ForEach(LargeFileType.allCases, id: \.self) { type in
                                Label(type.title, systemImage: type.systemIcon).tag(Optional(type))
                            }
                        }
                        .pickerStyle(.menu)
                        .help(localized("Filter by file type"))
                    }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    if mode == .folders {
                        folderScanRequest = UUID()
                    } else {
                        scanRequest = UUID()
                    }
                } label: {
                    Label(localized("Scan"), systemImage: "arrow.clockwise")
                }
                .disabled(
                    (mode == .folders && folderPhase == .scanning)
                        || (mode == .largeFiles && (model.phase == .scanning || model.isRemoving))
                )
                .help(mode == .folders ? localized("Analyze disk folders") : localized("Scan for large files"))
            }
        }
        .searchable(
            text: $searchText,
            placement: .toolbar,
            prompt: mode == .folders ? localized("Filter folders") : localized("Filter files")
        )
        .task {
            volumeStats = await Self.loadVolumeStats()
        }
        .task(id: folderScanRequest) {
            guard folderScanRequest != nil else { return }
            let targetDir = navigationStack.last
            folderPhase = .scanning
            folderEntries = []
            folderProgress = ScanProgress(message: localized("Preparing scan…"))
            let reporter = ProgressReporter { update in
                Task { @MainActor in
                    guard folderPhase == .scanning else { return }
                    folderProgress = update
                }
            }
            let found = await DiskAnalyzerEngine.shared.scanFolderBreakdown(in: targetDir, progress: reporter)
            guard !Task.isCancelled else {
                folderPhase = .idle
                return
            }
            folderEntries = found
            folderPhase = .loaded
        }
        .task(id: scanRequest) {
            guard scanRequest != nil else { return }
            let threshold = Int64(prefs.largeFileThresholdBytes)
            typeFilter = nil
            await model.scan { reporter in
                await DiskAnalyzerEngine.shared.scanLargeFiles(thresholdBytes: threshold, progress: reporter)
            }
        }
        .onChange(of: prefs.largeFileThresholdBytes) { _, _ in
            if model.phase == .loaded {
                scanRequest = UUID()
            }
        }
        .onChange(of: model.isRemoving) { _, isRemoving in
            guard !isRemoving else { return }
            Task { volumeStats = await Self.loadVolumeStats() }
        }
        .onChange(of: sortOrder) { _, newOrder in
            model.sort(using: newOrder)
        }
        .cleanupRemovalFlow(model, title: localized("Remove large files?"), actionTitle: localized("Remove"))
        .sheet(isPresented: $isConfirmingUninstall) {
            if let app = pendingUninstallApp {
                ConfirmationModal(
                    title: localized("Uninstall “%@”?", app.name),
                    subtitle: app.isRunning
                        ? localized("%@ is running and will be quit before removal. Save your documents.", app.name)
                        : "\(pendingUninstallRemnants.count) \(pendingUninstallRemnants.count == 1 ? localized("item") : localized("items")) · \(Formatting.bytes(pendingUninstallRemnants.reduce(0) { $0 + $1.size }))",
                    confirmationItems: pendingUninstallRemnants.map {
                        ConfirmationItem(name: "\($0.category.title) · \($0.displayName)", path: $0.path, size: $0.formattedSize)
                    },
                    confirmActionTitle: localized("Uninstall"),
                    note: CleanupOptions.current.deletionMode.confirmationNote,
                    onConfirm: { confirmAppUninstall() },
                    onCancel: {
                        isConfirmingUninstall = false
                        pendingUninstallApp = nil
                        pendingUninstallRemnants = []
                    }
                )
            }
        }
        .sheet(isPresented: $isConfirmingEntryRemoval) {
            if let entry = pendingRemoveEntry {
                ConfirmationModal(
                    title: localized("Remove “%@”?", entry.name),
                    subtitle: entry.formattedSize,
                    confirmationItems: [
                        ConfirmationItem(name: entry.name, path: entry.url.path, size: entry.formattedSize)
                    ],
                    confirmActionTitle: localized("Remove"),
                    note: CleanupOptions.current.deletionMode.confirmationNote,
                    onConfirm: { confirmEntryRemoval() },
                    onCancel: {
                        isConfirmingEntryRemoval = false
                        pendingRemoveEntry = nil
                    }
                )
            }
        }
        .alert(
            folderActionResult?.summaryTitle ?? localized("Done"),
            isPresented: $showsFolderActionResult,
            presenting: folderActionResult
        ) { _ in
            Button(localized("OK")) {}
        } message: { result in
            Text(result.summaryMessage)
        }
    }

    private func startAppUninstall(for entry: DiskFolderEntry) {
        guard !isLoadingUninstallRemnants, !isPerformingFolderAction else { return }
        let running = AppScanner.runningApplications()
        guard let app = entry.makeAppItem(running: running), !app.isProtected else { return }
        isLoadingUninstallRemnants = true
        pendingUninstallApp = app
        pendingUninstallRemnants = []
        Task {
            let found = await RemnantFinder.shared.findRemnants(
                for: app.bundleURL,
                bundleIdentifier: app.bundleIdentifier,
                appName: app.name
            )
            let selected = found.filter(\.isSelected)
            pendingUninstallRemnants = selected.isEmpty ? found : selected
            isLoadingUninstallRemnants = false
            isConfirmingUninstall = true
        }
    }

    private func confirmAppUninstall() {
        isConfirmingUninstall = false
        guard let app = pendingUninstallApp else { return }
        let remnants = pendingUninstallRemnants
        pendingUninstallApp = nil
        pendingUninstallRemnants = []
        guard !remnants.isEmpty else { return }
        let options = CleanupOptions.current
        isPerformingFolderAction = true
        Task {
            let report = await AppUninstallEngine.uninstall(app: app, remnants: remnants, options: options)
            isPerformingFolderAction = false
            let removed = Set(report.removedURLs.map(\.standardizedFileURL))
            if removed.contains(app.bundleURL.standardizedFileURL) {
                folderEntries.removeAll { $0.url.standardizedFileURL == app.bundleURL.standardizedFileURL }
            }
            folderActionResult = report.result
            showsFolderActionResult = true
            if report.result.success {
                PreferencesManager.shared.playCompletionSound()
            }
            volumeStats = await Self.loadVolumeStats()
        }
    }

    private func confirmEntryRemoval() {
        isConfirmingEntryRemoval = false
        guard let entry = pendingRemoveEntry else { return }
        pendingRemoveEntry = nil
        let options = CleanupOptions.current
        isPerformingFolderAction = true
        Task {
            let report = await DiskAnalyzerEngine.shared.removeBreakdownEntry(entry, options: options)
            isPerformingFolderAction = false
            let removed = Set(report.removedURLs.map(\.standardizedFileURL))
            folderEntries.removeAll { removed.contains($0.url.standardizedFileURL) }
            folderActionResult = report.result
            showsFolderActionResult = true
            if report.result.success {
                PreferencesManager.shared.playCompletionSound()
            }
            volumeStats = await Self.loadVolumeStats()
        }
    }

    @concurrent
    nonisolated private static func loadVolumeStats() async -> VolumeStats {
        DiskAnalyzerEngine.shared.getVolumeStats()
    }

    @ViewBuilder
    private var foldersContent: some View {
        VStack(spacing: 0) {
            if !navigationStack.isEmpty {
                folderBreadcrumbBar
                Divider()
            }
            switch folderPhase {
            case .idle:
                CleanupStartView(
                    title: localized("Disk breakdown"),
                    systemImage: "chart.bar.xaxis",
                    description: localized("Inspects which folders consume the most space on your Mac so you can drill down and locate heavy directories.")
                ) {
                    folderScanRequest = UUID()
                }
            case .scanning:
                CleanupProgressView(progress: folderProgress) {
                    folderPhase = folderEntries.isEmpty ? .idle : .loaded
                    folderScanRequest = nil
                }
            case .loaded where visibleFolders.isEmpty:
                ContentUnavailableView(
                    localized("Empty folder"),
                    systemImage: "folder",
                    description: Text(localized("No measurable files or subfolders found here."))
                )
            case .loaded:
                folderBreakdownList
            }
        }
    }

    private var folderBreadcrumbBar: some View {
        HStack(spacing: 6) {
            Button {
                navigationStack.removeLast()
                folderScanRequest = UUID()
            } label: {
                Label(localized("Back"), systemImage: "chevron.left")
                    .font(.callout)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(localized("Overview")) {
                navigationStack.removeAll()
                folderScanRequest = UUID()
            }
            .buttonStyle(.plain)
            .font(.callout)
            .foregroundStyle(.secondary)

            ForEach(Array(navigationStack.enumerated()), id: \.offset) { index, url in
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Button(url.lastPathComponent) {
                    navigationStack = Array(navigationStack.prefix(index + 1))
                    folderScanRequest = UUID()
                }
                .buttonStyle(.plain)
                .font(.callout.weight(index == navigationStack.count - 1 ? .semibold : .regular))
                .lineLimit(1)
            }

            Spacer()

            if let current = navigationStack.last {
                RevealInFinderButton(url: current)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.25))
    }

    private var folderBreakdownList: some View {
        let entries = visibleFolders
        let totalAnalyzed = max(1, entries.reduce(Int64(0)) { $0 + $1.size })
        let isDrilledDown = !navigationStack.isEmpty
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(entries) { entry in
                    let canUninstall = isDrilledDown && DiskAnalyzerEngine.shared.canUninstallApp(entry)
                    let canRemove = isDrilledDown && !canUninstall && DiskAnalyzerEngine.shared.canRemoveDirectly(entry)
                    DiskFolderRow(
                        entry: entry,
                        share: Double(entry.size) / Double(totalAnalyzed),
                        isBusy: isLoadingUninstallRemnants || isPerformingFolderAction,
                        onDrillDown: entry.isDirectory ? {
                            navigationStack.append(entry.url)
                            folderScanRequest = UUID()
                        } : nil,
                        onUninstall: canUninstall ? {
                            startAppUninstall(for: entry)
                        } : nil,
                        onRemove: canRemove ? {
                            pendingRemoveEntry = entry
                            isConfirmingEntryRemoval = true
                        } : nil
                    )
                    Divider().padding(.leading, 56)
                }
            }
            .padding(.vertical, 6)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Text(localized("%d items · %@ analyzed", entries.count, Formatting.bytes(entries.reduce(0) { $0 + $1.size })))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Text(localized("Click any folder to inspect its subfolders"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .hubFloatingBar(cornerRadius: nil)
        }
    }

    @ViewBuilder
    private var largeFilesContent: some View {
        switch model.phase {
        case .idle:
            CleanupStartView(
                title: localized("Large files"),
                systemImage: "internaldrive",
                description: localized("Scans for files larger than %@ in Downloads, Documents, Desktop, Movies, Music, and Pictures. Nothing is selected by default.", Formatting.bytes(Int64(prefs.largeFileThresholdBytes)))
            ) {
                scanRequest = UUID()
            }
        case .scanning:
            CleanupProgressView(progress: model.progress) {
                model.cancelScan()
                scanRequest = nil
            }
        case .loaded where model.items.isEmpty:
            ContentUnavailableView(
                localized("No large files"),
                systemImage: "checkmark.circle",
                description: Text(localized("No files larger than %@ in the analyzed folders.", Formatting.bytes(Int64(prefs.largeFileThresholdBytes))))
            )
        case .loaded:
            resultsTable
        }
    }

    private var resultsTable: some View {
        let visible = visibleItems
        let selectedVisible = visible.filter { model.selection.contains($0.id) }
        return Table(visible, selection: $highlightedRows, sortOrder: $sortOrder) {
            TableColumn("") { item in
                SelectionCheckbox(isOn: model.isSelected(item.id))
            }
            .width(22)
            TableColumn(localized("File"), value: \.name) { item in
                CleanupItemLabel(title: item.name, path: item.url.path, systemImage: item.fileType.systemIcon)
            }
            .width(min: 240, ideal: 400)
            TableColumn(localized("Type"), value: \.typeName) { item in
                Text(item.typeName)
                    .foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 150)
            TableColumn(localized("Modified"), value: \.lastModified) { item in
                Text(item.formattedDate)
                    .foregroundStyle(.secondary)
                    .help(Formatting.date(item.lastModified))
            }
            .width(min: 100, ideal: 130)
            TableColumn(localized("Size"), value: \.size) { item in
                SizeText(bytes: item.size)
            }
            .width(min: 80, ideal: 90)
            TableColumn("") { item in
                RevealInFinderButton(url: item.url)
            }
            .width(24)
        }
        .contextMenu(forSelectionType: LargeFileItem.ID.self) { ids in
            let targets = visible.filter { ids.contains($0.id) }
            if !targets.isEmpty {
                Button(localized("Reveal in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url))
                }
                Button(localized("Remove…"), role: .destructive) {
                    model.requestRemoval(targets)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SelectionControlBar(
                totalCount: visible.count,
                selectedCount: selectedVisible.count,
                selectedBytes: selectedVisible.reduce(0) { $0 + $1.size },
                actionTitle: localized("Remove…"),
                isBusy: model.isRemoving,
                onToggleAll: { model.setSelection($0, for: visible) },
                onAction: { model.requestRemoval(selectedVisible) }
            )
        }
    }
}

private struct DiskFolderRow: View {
    let entry: DiskFolderEntry
    let share: Double
    let isBusy: Bool
    let onDrillDown: (() -> Void)?
    let onUninstall: (() -> Void)?
    let onRemove: (() -> Void)?
    @State private var isHovered = false

    private var barColor: Color {
        if share > 0.4 { return .orange }
        if share > 0.2 { return .blue }
        return .teal
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                onDrillDown?()
            } label: {
                HStack(spacing: 12) {
                    if entry.isAppBundle {
                        Image(nsImage: AppIconCache.shared.icon(for: entry.url.path))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 28, height: 28)
                            .accessibilityHidden(true)
                    } else {
                        HubIcon(systemName: entry.icon, tint: entry.isDirectory ? barColor : .secondary, size: 28)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(entry.name)
                                .font(.body.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            Text(Formatting.percentage(share))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(entry.formattedSize)
                                .font(.body.weight(.medium))
                                .monospacedDigit()
                                .frame(minWidth: 72, alignment: .trailing)
                        }
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(.quaternary.opacity(0.6))
                                Capsule()
                                    .fill(barColor.gradient)
                                    .frame(width: max(4, proxy.size.width * min(1, max(0, share))))
                            }
                        }
                        .frame(height: 6)
                    }

                    if entry.isDirectory {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .frame(width: 12)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(onDrillDown == nil)

            if let onUninstall {
                Button {
                    onUninstall()
                } label: {
                    Label(localized("Uninstall…"), systemImage: "trash")
                        .labelStyle(.titleAndIcon)
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.red)
                .disabled(isBusy)
                .help(localized("Uninstall application and its remnants"))
            } else if let onRemove {
                Button {
                    onRemove()
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
                .disabled(isBusy)
                .help(localized("Remove item"))
            }

            RevealInFinderButton(url: entry.url)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background {
            if isHovered {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.quaternary.opacity(0.55))
                    .padding(.horizontal, 6)
            }
        }
        .help(entry.url.path)
        .onHover { isHovered = $0 }
    }
}

private struct VolumeUsageCard: View {
    let stats: VolumeStats

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Macintosh HD", systemImage: "internaldrive")
                    .font(.headline)
                Spacer()
                HStack(spacing: 8) {
                    if stats.purgeableBytes >= 1_073_741_824 {
                        Text(localized("%@ purgeable", stats.formattedPurgeable))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Text(String(format: localized("%@ available of %@"), stats.formattedFree, stats.formattedTotal))
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Gauge(value: stats.usedPercentage) {
                EmptyView()
            }
            .gaugeStyle(.linearCapacity)
            .tint(stats.usedPercentage > 0.9 ? .red : .accentColor)
            .accessibilityLabel(String(format: localized("Disk usage: %@"), stats.formattedPercentage))
        }
        .hubCard()
    }
}
