import SwiftUI
import AppKit

enum NotchSettingsTab: String, CaseIterable, Identifiable, Sendable {
    case overview
    case animations
    case modules
    case liveActivities
    case displays

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return localized("Overview")
        case .animations: return localized("Animations")
        case .modules: return localized("Modules")
        case .liveActivities: return localized("Live Activities")
        case .displays: return localized("Displays & Rules")
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "macbook"
        case .animations: return "sparkles"
        case .modules: return "square.grid.2x2.fill"
        case .liveActivities: return "waveform.badge.magnifyingglass"
        case .displays: return "display.2"
        }
    }

    var tint: Color {
        switch self {
        case .overview: return .indigo
        case .animations: return .purple
        case .modules: return .blue
        case .liveActivities: return .pink
        case .displays: return .cyan
        }
    }
}

enum NotchAccordionSectionID: String, CaseIterable, Identifiable {
    case size
    case interaction
    case animations
    case modules
    case liveActivities
    case hud
    case displays
    case exclusions

    var id: String { rawValue }
}

struct DynamicNotchView: View {
    private let windowController = NotchWindowController.shared
    private let displayManager = DisplayManager.shared
    @Bindable private var preferences = NotchPreferences.shared

    @State private var selectedTab: NotchSettingsTab = .overview
    @State private var expandedSections: Set<NotchAccordionSectionID> = []
    @State private var filterText = ""

    init() {}

    private var activeTabSections: Set<NotchAccordionSectionID> {
        switch selectedTab {
        case .overview: return [.size, .interaction]
        case .animations: return [.animations]
        case .modules: return [.modules]
        case .liveActivities: return [.liveActivities, .hud]
        case .displays: return [.displays, .exclusions]
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HubModuleHeader(
                title: localized("Dynamic Notch"),
                subtitle: localized("Native Dynamic Island for physical MacBook notches and floating virtual notches."),
                systemImage: "slider.horizontal.below.square.and.square.filled",
                tint: selectedTab.tint
            ) {
                HStack(spacing: 8) {
                    StatusBadge(
                        displayManager.hasPhysicalNotch ? localized("Physical notch") : localized("Virtual notch"),
                        icon: displayManager.hasPhysicalNotch ? "macbook" : "display",
                        color: displayManager.hasPhysicalNotch ? .indigo : .cyan
                    )

                    Button {
                        windowController.toggleExpanded()
                    } label: {
                        Label(
                            windowController.isExpanded ? localized("Stop preview") : localized("Preview notch"),
                            systemImage: windowController.isExpanded ? "stop.fill" : "play.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(windowController.isExpanded ? .orange : selectedTab.tint)
                    .controlSize(.regular)
                    .fixedSize()
                    .help(windowController.isExpanded ? localized("Collapse notch on all displays") : localized("Expand notch on all displays"))
                }
            } bottomBar: {
                HubTabBar(
                    tabs: Array(NotchSettingsTab.allCases),
                    selection: $selectedTab,
                    title: \.title,
                    systemImage: \.systemImage,
                    tint: \.tint
                )
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch selectedTab {
                    case .overview:
                        overviewTabContent
                    case .animations:
                        HubAccordionSection(
                            title: localized("Notch Animations"),
                            subtitle: localized("Interactive companions and retro arcade scenes that react to your typing and clicks"),
                            badgeText: preferences.idleAnimation == .none
                                ? localized("Disabled")
                                : "\(preferences.idleAnimation.title) • \(preferences.idleInteractionMode.shortTitle)",
                            badgeColor: preferences.idleAnimation.tint,
                            systemImage: preferences.idleAnimation == .none ? "sparkles" : preferences.idleAnimation.iconName,
                            tint: preferences.idleAnimation == .none ? .purple : preferences.idleAnimation.tint,
                            isExpanded: $expandedSections.contains(.animations)
                        ) {
                            NotchIdleAnimationSection()
                        }
                    case .modules:
                        HubAccordionSection(
                            title: localized("Modules, Tabs and Customization"),
                            subtitle: localized("Enable, reorder, and expand each module to configure its features"),
                            badgeText: localized("%d of %d active", preferences.availableTabs.count, NotchTab.allCases.count),
                            badgeColor: .blue,
                            systemImage: "square.grid.2x2.fill",
                            tint: .blue,
                            isExpanded: $expandedSections.contains(.modules)
                        ) {
                            NotchModulesSection()
                        }
                    case .liveActivities:
                        HubAccordionSection(
                            title: localized("Live Activities (Dynamic Island)"),
                            subtitle: localized("Priority between Music, Timer, Calendar, and Battery when notch is closed"),
                            badgeText: preferences.liveActivityLayout.title,
                            badgeColor: .pink,
                            systemImage: "waveform.badge.magnifyingglass",
                            tint: .pink,
                            isExpanded: $expandedSections.contains(.liveActivities)
                        ) {
                            NotchLiveActivitySection()
                        }

                        HubAccordionSection(
                            title: localized("Volume & Brightness HUD"),
                            subtitle: localized("Replace default macOS HUD with a compact indicator inside the notch"),
                            badgeText: preferences.enableSystemHUD ? localized("Enabled") : localized("Disabled"),
                            badgeColor: preferences.enableSystemHUD ? .green : .secondary,
                            systemImage: "speaker.wave.3.fill",
                            tint: .green,
                            isExpanded: $expandedSections.contains(.hud)
                        ) {
                            NotchHUDSection()
                        }
                    case .displays:
                        HubAccordionSection(
                            title: localized("Displays and Monitors"),
                            subtitle: localized("Choose which displays show the hardware or virtual notch"),
                            badgeText: preferences.displayTargetMode.localizedTitle,
                            badgeColor: .cyan,
                            systemImage: "display.2",
                            tint: .cyan,
                            isExpanded: $expandedSections.contains(.displays)
                        ) {
                            NotchDisplaySection()
                        }

                        HubAccordionSection(
                            title: localized("Excluded Apps and Fullscreen"),
                            subtitle: localized("Automatically hide the notch in fullscreen or specific applications"),
                            badgeText: localized("%d excluded", preferences.excludedAppBundleIDs.count),
                            badgeColor: .orange,
                            systemImage: "eye.slash.fill",
                            tint: .orange,
                            isExpanded: $expandedSections.contains(.exclusions)
                        ) {
                            NotchExclusionSection()
                        }

                        NotchResetSection()
                    }
                }
                .padding(HubMetrics.pagePadding)
                .animation(.snappy(duration: 0.24, extraBounce: 0), value: selectedTab)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                let allExpanded = activeTabSections.isSubset(of: expandedSections)
                AccordionExpandToolbarButton(allExpanded: allExpanded) {
                    if allExpanded {
                        expandedSections.subtract(activeTabSections)
                    } else {
                        expandedSections.formUnion(activeTabSections)
                    }
                }
            }
        }
        .accordionFilter($filterText)
    }

    // MARK: - Overview Tab

    private var overviewTabContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            quickHighlightsBar

            HubAccordionSection(
                title: localized("Size, MacBook Layout and Appearance"),
                subtitle: localized("MacBook hardware notch optimization, expanded dimensions, corners, and shadow"),
                badgeText: localized("%d pt", Int(preferences.openNotchWidth)),
                badgeColor: .indigo,
                systemImage: "macbook",
                tint: .indigo,
                isExpanded: $expandedSections.contains(.size)
            ) {
                NotchSizeSection()
            }

            HubAccordionSection(
                title: localized("Interaction and General Behavior"),
                subtitle: localized("Hover to expand, scroll gestures, tab labels, and haptic feedback"),
                badgeText: preferences.hoverToExpand
                    ? localized("Hover (%@)", String(format: "%.2fs", preferences.hoverDelay))
                    : localized("On click"),
                badgeColor: .teal,
                systemImage: "hand.point.up.left.fill",
                tint: .teal,
                isExpanded: $expandedSections.contains(.interaction)
            ) {
                NotchGeneralSection()
            }
        }
    }

    private var quickHighlightsBar: some View {
        HStack(spacing: 10) {
            quickJumpTile(
                title: localized("Animations"),
                value: preferences.idleAnimation == .none ? localized("Disabled") : preferences.idleAnimation.title,
                icon: preferences.idleAnimation == .none ? "sparkles" : preferences.idleAnimation.iconName,
                tint: preferences.idleAnimation == .none ? .purple : preferences.idleAnimation.tint
            ) {
                withAnimation(.snappy(duration: 0.24, extraBounce: 0)) {
                    selectedTab = .animations
                }
            }

            quickJumpTile(
                title: localized("Modules"),
                value: localized("%d of %d active", preferences.availableTabs.count, NotchTab.allCases.count),
                icon: "square.grid.2x2.fill",
                tint: .blue
            ) {
                withAnimation(.snappy(duration: 0.24, extraBounce: 0)) {
                    selectedTab = .modules
                }
            }

            quickJumpTile(
                title: localized("Live Activities"),
                value: preferences.liveActivityLayout.title,
                icon: "waveform.badge.magnifyingglass",
                tint: .pink
            ) {
                withAnimation(.snappy(duration: 0.24, extraBounce: 0)) {
                    selectedTab = .liveActivities
                }
            }
        }
    }

    private func quickJumpTile(
        title: String,
        value: String,
        icon: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                HubIcon(systemName: icon, tint: tint, size: 28)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(value)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .hubCard(cornerRadius: 12, padding: 11, isInteractive: true)
        }
        .buttonStyle(.plain)
    }
}
