import SwiftUI

struct HubModuleHeader<Accessory: View, BottomBar: View>: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let tint: Color
    private let hasBottomBar: Bool
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var bottomBar: () -> BottomBar

    init(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        @ViewBuilder accessory: @escaping () -> Accessory,
        @ViewBuilder bottomBar: @escaping () -> BottomBar
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.tint = tint
        self.hasBottomBar = BottomBar.self != EmptyView.self
        self.accessory = accessory
        self.bottomBar = bottomBar
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HubPageHeader(
                    title: title,
                    subtitle: subtitle,
                    systemImage: systemImage,
                    tint: tint
                ) {
                    accessory()
                }
                .padding(.horizontal, HubMetrics.pagePadding)
                .padding(.top, 16)
                .padding(.bottom, hasBottomBar ? 0 : 14)

                if hasBottomBar {
                    bottomBar()
                        .padding(.horizontal, HubMetrics.pagePadding)
                        .padding(.bottom, 12)
                }
            }
            .background(.bar)

            Divider()
        }
    }
}

extension HubModuleHeader where BottomBar == EmptyView {
    init(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        @ViewBuilder accessory: @escaping () -> Accessory
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            systemImage: systemImage,
            tint: tint,
            accessory: accessory,
            bottomBar: { EmptyView() }
        )
    }
}

extension HubModuleHeader where Accessory == EmptyView, BottomBar == EmptyView {
    init(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            systemImage: systemImage,
            tint: tint,
            accessory: { EmptyView() },
            bottomBar: { EmptyView() }
        )
    }
}

struct HubTabBar<Tab: Hashable & Identifiable, TrailingAccessory: View>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    let title: (Tab) -> String
    let systemImage: (Tab) -> String
    let tint: (Tab) -> Color
    var badge: ((Tab) -> String?)? = nil
    var onReorder: ((_ source: Tab, _ target: Tab) -> Void)? = nil
    @ViewBuilder var trailingAccessory: () -> TrailingAccessory

    @Namespace private var pillNamespace

    var body: some View {
        HStack(spacing: 8) {
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(tabs) { tab in
                        tabView(for: tab)
                    }
                }
                .padding(4)
                .frame(maxWidth: .infinity)
                .glassEffect(.regular, in: Capsule())
            }
            .frame(maxWidth: .infinity)

            trailingAccessory()
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func tabView(for tab: Tab) -> some View {
        let button = tabButton(for: tab)
        if let onReorder {
            button
                .draggable(String(describing: tab.id)) {
                    Label(title(tab), systemImage: systemImage(tab))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .dropDestination(for: String.self) { items, _ in
                    guard let raw = items.first,
                          let source = tabs.first(where: { String(describing: $0.id) == raw }),
                          source != tab else { return false }
                    withAnimation(.snappy(duration: 0.2)) {
                        onReorder(source, tab)
                    }
                    return true
                }
        } else {
            button
        }
    }

    private func tabButton(for tab: Tab) -> some View {
        let isSelected = selection == tab
        let tabTint = tint(tab)
        return Button {
            guard !isSelected else { return }
            withAnimation(.snappy(duration: 0.24, extraBounce: 0.04)) {
                selection = tab
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: systemImage(tab))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSelected ? tabTint : .secondary)
                Text(title(tab))
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                if let badgeText = badge?(tab), !badgeText.isEmpty {
                    Text(badgeText)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.22), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(tabTint.opacity(0.16))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(tabTint.opacity(0.32), lineWidth: 0.8)
                        )
                        .matchedGeometryEffect(id: "hub_tab_bar_pill", in: pillNamespace)
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

extension HubTabBar where TrailingAccessory == EmptyView {
    init(
        tabs: [Tab],
        selection: Binding<Tab>,
        title: @escaping (Tab) -> String,
        systemImage: @escaping (Tab) -> String,
        tint: @escaping (Tab) -> Color,
        badge: ((Tab) -> String?)? = nil,
        onReorder: ((_ source: Tab, _ target: Tab) -> Void)? = nil
    ) {
        self.init(
            tabs: tabs,
            selection: selection,
            title: title,
            systemImage: systemImage,
            tint: tint,
            badge: badge,
            onReorder: onReorder,
            trailingAccessory: { EmptyView() }
        )
    }
}

struct HubAccordionSection<Content: View>: View {
    let title: String
    let subtitle: String
    var badgeText: String? = nil
    var badgeColor: Color = .accentColor
    let systemImage: String
    let tint: Color
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content

    @State private var isHoveringHeader = false
    @Environment(\.accordionFilter) private var filter

    private var matchesFilter: Bool {
        filter.isEmpty
            || title.localizedCaseInsensitiveContains(filter)
            || subtitle.localizedCaseInsensitiveContains(filter)
            || (badgeText?.localizedCaseInsensitiveContains(filter) ?? false)
    }

    var body: some View {
        if matchesFilter { section }
    }

    private var section: some View {
        let shown = isExpanded || !filter.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.22, extraBounce: 0)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    HubIcon(systemName: systemImage, tint: tint)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if let badgeText, !badgeText.isEmpty {
                        Text(badgeText)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(badgeColor)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(badgeColor.opacity(0.13))
                            )
                            .fixedSize()
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(shown ? 90 : 0))
                        .frame(width: 16)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.primary.opacity(isHoveringHeader && !shown ? 0.025 : 0))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHoveringHeader = hovering
            }

            if shown {
                Divider()
                    .padding(.horizontal, 16)

                VStack(alignment: .leading, spacing: 12) {
                    content()
                }
                .padding(16)
                .transition(.opacity)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(shown ? tint.opacity(0.32) : Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
    }
}

struct HubSettingRowLabel: View {
    let title: String
    var subtitle: String?
    let systemImage: String
    let tint: Color

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } icon: {
            HubIcon(systemName: systemImage, tint: tint)
        }
    }
}

private struct HubSettingRowTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(title)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(.primary)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct HubToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            HubSettingRowTitle(title: title, subtitle: subtitle)

            Spacer(minLength: 12)

            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 2)
    }
}

struct HubSliderRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            HubSettingRowTitle(title: title, subtitle: subtitle)

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Slider(value: $value, in: range, step: step)
                    .labelsHidden()
                    .frame(width: 165)

                Text(format(value))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .frame(minWidth: 58, alignment: .center)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
            }
            .fixedSize()
        }
        .padding(.vertical, 2)
    }
}

struct HubStepperRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 1
    let valueLabel: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            HubSettingRowTitle(title: title, subtitle: subtitle)

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Text(valueLabel)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )

                Stepper("", value: $value, in: range, step: step)
                    .labelsHidden()
            }
            .fixedSize()
        }
        .padding(.vertical, 2)
    }
}
