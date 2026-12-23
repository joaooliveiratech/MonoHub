import SwiftUI

struct AIQuotaPanelView: View {
    private let quota = QuotaManager.shared
    private let prefs = QuotaPreferencesManager.shared

    enum TabSelection: Hashable {
        case all
        case provider(ProviderType)
    }

    @State private var selectedTab: TabSelection = .all
    @State private var transitionForward = true
    @State private var hoveredTab: TabSelection?
    @Namespace private var tabNamespace

    private static let tabTransition: Animation = .spring(response: 0.30, dampingFraction: 0.84)

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            PanelHeader(
                title: localized("AI Quotas"),
                subtitle: healthSummary,
                symbol: AIQuotaStyle.symbol,
                tint: AIQuotaStyle.tint
            ) {
                HStack(spacing: 4) {
                    if let primary = prefs.primaryProvider {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 8.5))
                                .foregroundStyle(.yellow)
                            Text(primary.displayName)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                        .help(localized("Primary Model"))
                    }
                    refreshButton
                }
            }

            if activeProviders.count > 1 {
                providerPicker
            }

            content

            footer
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var activeProviders: [ProviderType] {
        let base = prefs.enabledProviders.isEmpty ? [.claude] : prefs.enabledProviders
        if let pinned = prefs.primaryProvider, base.contains(pinned) {
            return [pinned] + base.filter { $0 != pinned }
        }
        return base
    }

    private var resolvedTab: TabSelection {
        if case .provider(let provider) = selectedTab, !activeProviders.contains(provider) {
            return .all
        }
        return activeProviders.count > 1 ? selectedTab : .provider(activeProviders[0])
    }

    private func tabIndex(for tab: TabSelection) -> Int {
        switch tab {
        case .all: return 0
        case .provider(let provider):
            return (activeProviders.firstIndex(of: provider) ?? 0) + 1
        }
    }

    private func selectTab(_ target: TabSelection) {
        let current = resolvedTab
        guard target != current else { return }
        transitionForward = tabIndex(for: target) >= tabIndex(for: current)
        withAnimation(Self.tabTransition) {
            selectedTab = target
        }
    }

    private var directionalTabTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: transitionForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: transitionForward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    private static let tabbedContentHeight: CGFloat = 396

    @ViewBuilder
    private var content: some View {
        if activeProviders.count > 1 {
            ZStack(alignment: .top) {
                switch resolvedTab {
                case .all:
                    ScrollView(.vertical) {
                        VStack(spacing: 8) {
                            ForEach(activeProviders) { provider in
                                ProviderQuotaCard(status: quota.status(for: provider), isCompact: true) {
                                    selectTab(.provider(provider))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                    .scrollIndicators(.never)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .id("tab-all")
                    .transition(directionalTabTransition)

                case .provider(let provider):
                    ScrollView(.vertical) {
                        ProviderQuotaCard(status: quota.status(for: provider), isCompact: false)
                            .frame(maxWidth: .infinity, alignment: .top)
                    }
                    .scrollIndicators(.never)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .id("tab-\(provider.id)")
                    .transition(directionalTabTransition)
                }
            }
            .frame(height: Self.tabbedContentHeight, alignment: .top)
            .clipped()
        } else {
            ScrollView(.vertical) {
                ProviderQuotaCard(status: quota.status(for: activeProviders[0]), isCompact: false)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: Self.tabbedContentHeight)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var refreshButton: some View {
        Button {
            Task { await quota.refreshAll(force: true) }
        } label: {
            Image(systemName: "arrow.clockwise")
                .symbolEffect(.rotate, options: .repeating, isActive: quota.isRefreshing)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless)
        .keyboardShortcut("r")
        .help(localized("Refresh now (⌘R)"))
        .accessibilityLabel(localized("Refresh"))
        .disabled(quota.isRefreshing)
    }

    @ViewBuilder
    private var providerPicker: some View {
        let trackShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        if activeProviders.count <= 4 {
            HStack(spacing: 3) {
                glassSegmentButton(title: localized("All"), provider: nil, tab: .all, equalWidth: true)
                ForEach(activeProviders) { provider in
                    glassSegmentButton(
                        title: provider.displayName,
                        provider: provider,
                        tab: .provider(provider),
                        equalWidth: true
                    )
                }
            }
            .padding(3)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(0.06), in: trackShape)
            .overlay(trackShape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(localized("Provider"))
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 3) {
                    glassSegmentButton(title: localized("All"), provider: nil, tab: .all, equalWidth: false)
                    ForEach(activeProviders) { provider in
                        glassSegmentButton(
                            title: provider.displayName,
                            provider: provider,
                            tab: .provider(provider),
                            equalWidth: false
                        )
                    }
                }
                .padding(3)
            }
            .scrollIndicators(.never)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(0.06), in: trackShape)
            .overlay(trackShape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }

    private func glassSegmentButton(
        title: String,
        provider: ProviderType?,
        tab: TabSelection,
        equalWidth: Bool
    ) -> some View {
        let isSelected = resolvedTab == tab
        let isHovered = hoveredTab == tab && !isSelected
        let pillShape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)

        return Button {
            selectTab(tab)
        } label: {
            HStack(spacing: 4.5) {
                if let provider {
                    BrandIcon(provider: provider, size: 11, tinted: isSelected)
                        .opacity(isSelected ? 1.0 : 0.72)
                }
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, equalWidth ? 6 : 10)
            .padding(.vertical, 5.5)
            .frame(maxWidth: equalWidth ? .infinity : nil)
            .background {
                if isSelected {
                    pillShape
                        .fill(Color.primary.opacity(0.14))
                        .overlay(
                            pillShape.strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.28), .white.opacity(0.06)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.75
                            )
                        )
                        .shadow(color: .black.opacity(0.14), radius: 2, y: 1)
                        .matchedGeometryEffect(id: "aiquota-active-tab", in: tabNamespace)
                } else if isHovered {
                    pillShape
                        .fill(Color.primary.opacity(0.055))
                }
            }
            .contentShape(pillShape)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
                .padding(.horizontal, 6)
                .padding(.bottom, 4)

            HStack(spacing: 6) {
                if let lastRefreshed = quota.lastRefreshed {
                    Text(localized("Updated %@", lastRefreshed.formatted(.relative(presentation: .named))))
                } else {
                    Text(localized("Not yet updated"))
                }
                Spacer()
                if prefs.batterySaverEnabled && ProcessInfo.processInfo.isLowPowerModeEnabled {
                    Label(localized("Eco"), systemImage: "leaf.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.green)
                }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 8)
            .padding(.bottom, 2)

            PanelActionRow(title: localized("Configure AI Quotas…"), symbol: "gearshape") {
                AIQuotaStatusItemController.shared.openSettings()
            }
            PanelActionRow(title: localized("Open MonoHub"), symbol: "square.grid.2x2") {
                AIQuotaStatusItemController.shared.closePanel(animated: true)
                MainWindowController.shared.show(item: .dashboard)
            }
        }
    }

    private var statuses: [ProviderStatus] {
        activeProviders.map { quota.status(for: $0) }
    }

    private var healthSummary: String {
        let errors = statuses.filter(\.state.isError).count
        if errors > 0 {
            return errors == 1 ? localized("1 provider needs attention") : localized("%d providers need attention", errors)
        }
        let trackedPercent: (ProviderStatus) -> Double = { status in
            let preferred = prefs.preferredWindowID(for: status.provider)
            return status.primaryUsagePercent(preferredWindowID: preferred) ?? status.peakUsagePercent
        }
        let critical = statuses.filter { trackedPercent($0) >= prefs.criticalThreshold }.count
        if critical > 0 {
            return critical == 1 ? localized("1 limit at critical level") : localized("%d limits at critical level", critical)
        }
        let high = statuses.filter { trackedPercent($0) >= prefs.warningThreshold }.count
        if high > 0 {
            return high == 1 ? localized("1 limit at high level") : localized("%d limits at high level", high)
        }
        return localized("All limits healthy")
    }
}
