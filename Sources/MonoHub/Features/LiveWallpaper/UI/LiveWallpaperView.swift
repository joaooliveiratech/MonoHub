import AppKit
import SwiftUI

enum LiveWallpaperSubTab: String, CaseIterable, Identifiable, Sendable {
    case library
    case catalog
    case shaders
    case sources
    case power

    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: return localized("Library")
        case .catalog: return localized("Online Catalog")
        case .shaders: return localized("Metal Shaders")
        case .sources: return localized("Sources")
        case .power: return localized("Power & Displays")
        }
    }

    var systemImage: String {
        switch self {
        case .library: return "photo.stack"
        case .catalog: return "globe"
        case .shaders: return "sparkles.rectangle.stack"
        case .sources: return "server.rack"
        case .power: return "bolt.batteryblock"
        }
    }

    var tint: Color {
        switch self {
        case .library: return .indigo
        case .catalog: return .blue
        case .shaders: return .purple
        case .sources: return .teal
        case .power: return .green
        }
    }
}

struct LiveWallpaperView: View {
    @Bindable private var engine = WallpaperEngine.shared
    @State private var selectedTab: LiveWallpaperSubTab = .library
    @State private var showReorderPopover = false

    var body: some View {
        VStack(spacing: 0) {
            HubModuleHeader(
                title: localized("Live Wallpapers"),
                subtitle: localized("Hardware-decoded animated wallpapers, Metal shaders, and battery Smart Pause."),
                systemImage: "sparkles.tv",
                tint: selectedTab.tint
            ) {
                HStack(spacing: 8) {
                    liveStatusBadge

                    Button {
                        engine.toggleManualPause()
                    } label: {
                        Label(
                            engine.isManuallyPaused ? localized("Resume") : localized("Pause"),
                            systemImage: engine.isManuallyPaused ? "play.fill" : "pause.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(engine.isManuallyPaused ? .green : selectedTab.tint)
                    .controlSize(.regular)
                    .fixedSize()
                }
            } bottomBar: {
                HubTabBar(
                    tabs: engine.tabOrder,
                    selection: $selectedTab,
                    title: \.title,
                    systemImage: \.systemImage,
                    tint: \.tint,
                    badge: { tab in
                        (tab == .shaders && !engine.metalShadersEnabled) ? localized("Off") : nil
                    },
                    onReorder: { source, target in
                        engine.moveTab(source, before: target)
                    }
                ) {
                    Button {
                        showReorderPopover.toggle()
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular, in: Circle())
                    .help(localized("Reorder tabs"))
                    .popover(isPresented: $showReorderPopover, arrowEdge: .bottom) {
                        tabReorderPopover
                    }
                }
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: HubMetrics.sectionSpacing) {
                        Color.clear
                            .frame(height: 0)
                            .id("live-wallpaper-top")

                        if let banner = engine.statusBannerMessage {
                            statusBanner(text: banner, tint: .green) {
                                engine.statusBannerMessage = nil
                            }
                        }

                        if let errorText = engine.catalogErrorMessage {
                            statusBanner(text: errorText, tint: .orange) {
                                engine.catalogErrorMessage = nil
                            }
                        }

                        if engine.connectedDisplays.count > 1 &&
                            (selectedTab == .library || selectedTab == .catalog || selectedTab == .shaders) {
                            targetDisplaySelectorBar
                        }

                        switch selectedTab {
                        case .library:
                            WallpaperLibraryTab()
                        case .catalog:
                            WallpaperCatalogTab(onPageChanged: {
                                withAnimation(.snappy(duration: 0.2)) {
                                    proxy.scrollTo("live-wallpaper-top", anchor: .top)
                                }
                            })
                        case .shaders:
                            WallpaperShadersTab()
                        case .sources:
                            WallpaperSourcesTab()
                        case .power:
                            WallpaperPowerTab()
                        }
                    }
                    .padding(HubMetrics.pagePadding)
                }
            }
        }
        .onAppear {
            engine.refreshConnectedDisplays()
            engine.refreshCacheSize()
            engine.refreshAPIKeyStatus()
            if let first = engine.tabOrder.first, !engine.tabOrder.contains(selectedTab) {
                selectedTab = first
            }
        }
    }

    private var targetDisplaySelectorBar: some View {
        HStack(spacing: 8) {
            Label(localized("Target Display"), systemImage: "display.2")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    displayTargetPill(id: nil, title: localized("All Displays"), systemImage: "rectangle.on.rectangle")
                    ForEach(engine.connectedDisplays) { display in
                        displayTargetPill(
                            id: display.id,
                            title: display.name,
                            systemImage: display.isMain ? "laptopcomputer" : "display"
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func displayTargetPill(id: String?, title: String, systemImage: String) -> some View {
        let isSelected = engine.selectedTargetDisplayID == id
        return Button {
            withAnimation(.snappy(duration: 0.16)) {
                engine.selectedTargetDisplayID = id
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Color.accentColor.opacity(0.2))
                        .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 0.75))
                } else {
                    Capsule()
                        .fill(.quaternary.opacity(0.35))
                }
            }
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    private var tabReorderPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(localized("Tab Order"))
                    .font(.headline)
                Spacer()
                Button(localized("Reset")) {
                    withAnimation(.snappy(duration: 0.2)) {
                        engine.resetTabOrder()
                    }
                }
                .buttonStyle(.link)
                .font(.caption)
            }

            Text(localized("Drag tabs directly in the bar or use the arrows below."))
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            ForEach(Array(engine.tabOrder.enumerated()), id: \.element.id) { index, tab in
                HStack(spacing: 8) {
                    Image(systemName: tab.systemImage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    Text(tab.title)
                        .font(.callout)
                    Spacer()
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            engine.moveTab(tab, offset: -1)
                        }
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(index == 0)

                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            engine.moveTab(tab, offset: 1)
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(index == engine.tabOrder.count - 1)
                }
            }
        }
        .padding(14)
        .frame(width: 260)
    }

    private var liveStatusBadge: some View {
        let orderedDecisions: [DisplayPlaybackDecision] = engine.connectedDisplays.compactMap {
            engine.displayDecisions[$0.id]
        }
        let total = orderedDecisions.count
        let playingCount = orderedDecisions.filter(\.shouldPlay).count

        if total > 1 && playingCount > 0 && playingCount < total {
            return StatusBadge(
                "\(playingCount)/\(total) \(localized("Playing"))",
                icon: "play.circle.fill",
                color: .green
            )
        }
        if playingCount > 0 {
            return StatusBadge(
                WallpaperPauseReason.playing.label,
                icon: "play.circle.fill",
                color: .green
            )
        }
        let mainDisplay = engine.connectedDisplays.first(where: \.isMain) ?? engine.connectedDisplays.first
        let reason = mainDisplay.flatMap { engine.displayDecisions[$0.id]?.reason } ?? .playing
        let isPlaying = !reason.isPaused
        return StatusBadge(
            reason.label,
            icon: isPlaying ? "play.circle.fill" : "pause.circle.fill",
            color: isPlaying ? .green : .orange
        )
    }

    private func statusBanner(text: String, tint: Color, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: tint == .green ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(tint)
            Text(text)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(tint.opacity(0.25), lineWidth: 0.5)
        )
    }
}
