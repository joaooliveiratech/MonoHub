import AppKit
import SwiftUI

enum AIQuotaSettingsSectionID: String, CaseIterable, Identifiable {
    case providers
    case menuBar
    case refresh
    case alerts
    case antigravity
    case apiKeys

    var id: String { rawValue }
}

struct AIQuotaView: View {
    @Bindable private var prefs = QuotaPreferencesManager.shared
    private let quota = QuotaManager.shared

    @State private var customClaudeToken = ""
    @State private var apiKeys: [ProviderType: String] = [:]
    @State private var didLoadSecrets = false
    @State private var alertsAllowed = true
    @State private var savedConfirmation = false
    @State private var isRescanning = false
    @State private var isDetecting = false
    @State private var detectionMessage: String?
    @State private var testAlertStatus: String?
    @State private var expandedSections: Set<AIQuotaSettingsSectionID> = []
    @State private var filterText = ""

    private static let keyedProviders: [ProviderType] = ProviderType.allCases.filter {
        $0.usesAPIKey || $0 == .codex || $0 == .copilot || $0 == .cursor
    }

    private var activeSectionIDs: [AIQuotaSettingsSectionID] {
        var ids: [AIQuotaSettingsSectionID] = [.providers, .menuBar, .refresh, .alerts]
        if prefs.isProviderEnabled(.antigravity) {
            ids.append(.antigravity)
        }
        ids.append(.apiKeys)
        return ids
    }

    private var allExpanded: Bool {
        activeSectionIDs.allSatisfy { expandedSections.contains($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HubModuleHeader(
                title: localized("AI Quotas"),
                subtitle: localized("Track usage, pacing, credits, and rate-limit resets without consuming tokens."),
                systemImage: "chart.bar.doc.horizontal",
                tint: .indigo
            ) {
                StatusBadge(
                    "\(prefs.enabledProviders.count)/\(prefs.providerOrder.count)",
                    icon: "sparkles",
                    color: .indigo
                )
            }

            ScrollView {
                VStack(spacing: 10) {
                    if !prefs.enabledProviders.isEmpty {
                        livePreviewCard
                    }

                HubAccordionSection(
                    title: localized("Providers"),
                    subtitle: localized("Drag to reorder, star to pin as Primary Model, or auto-detect locally installed tools. Only enabled providers are queried."),
                    badgeText: "\(prefs.enabledProviders.count)/\(prefs.providerOrder.count)",
                    badgeColor: .indigo,
                    systemImage: "sparkles",
                    tint: .indigo,
                    isExpanded: $expandedSections.contains(.providers)
                ) {
                    providersSection
                }

                HubAccordionSection(
                    title: localized("Menu Bar"),
                    subtitle: localized("Choose what appears in the menu bar, set your Primary Model and tracked window, and customize style."),
                    badgeText: prefs.showInMenuBar ? "\(prefs.menuBarScope.shortTitle) · \(prefs.displayMode.title)" : localized("Disabled"),
                    badgeColor: prefs.showInMenuBar ? .blue : .secondary,
                    systemImage: "menubar.rectangle",
                    tint: .blue,
                    isExpanded: $expandedSections.contains(.menuBar)
                ) {
                    menuBarSection
                }

                HubAccordionSection(
                    title: localized("Refresh & Battery"),
                    subtitle: localized("Background polling interval, Low Power Mode battery saver, and local session rescan."),
                    badgeText: prefs.availableIntervals.first(where: { $0.seconds == prefs.refreshInterval })?.label ?? "",
                    badgeColor: .teal,
                    systemImage: "arrow.clockwise.circle.fill",
                    tint: .teal,
                    isExpanded: $expandedSections.contains(.refresh)
                ) {
                    refreshSection
                }

                HubAccordionSection(
                    title: localized("Alerts"),
                    subtitle: localized("Tiered warning & critical thresholds, fast burn-rate alerts, and quota renewal notifications."),
                    badgeText: prefs.notificationsEnabled ? "\(Int(prefs.warningThreshold))% / \(Int(prefs.criticalThreshold))%" : localized("Disabled"),
                    badgeColor: prefs.notificationsEnabled ? thresholdColor(prefs.warningThreshold) : .secondary,
                    systemImage: "bell.badge.fill",
                    tint: .orange,
                    isExpanded: $expandedSections.contains(.alerts)
                ) {
                    alertsSection
                }

                if prefs.isProviderEnabled(.antigravity) {
                    HubAccordionSection(
                        title: localized("Antigravity"),
                        subtitle: localized("Queries in the background via CLI when IDE is closed."),
                        badgeText: prefs.antigravityCLIEnabled ? localized("Enabled") : localized("Disabled"),
                        badgeColor: prefs.antigravityCLIEnabled ? .green : .secondary,
                        systemImage: "terminal.fill",
                        tint: .purple,
                        isExpanded: $expandedSections.contains(.antigravity)
                    ) {
                        antigravitySection
                    }
                }

                HubAccordionSection(
                    title: localized("API Keys"),
                    subtitle: localized("Keys stay encrypted locally and are never written in plain text or synced to the cloud."),
                    badgeText: "\(configuredKeysCount) \(localized("configured"))",
                    badgeColor: configuredKeysCount > 0 ? .pink : .secondary,
                    systemImage: "key.fill",
                    tint: .pink,
                    isExpanded: $expandedSections.contains(.apiKeys)
                ) {
                    apiKeysSection
                }
            }
                .padding(20)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await quota.refreshAll(force: true) }
                } label: {
                    Label(localized("Refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(quota.isRefreshing)
                .help(localized("Query active providers now"))

                AccordionExpandToolbarButton(allExpanded: allExpanded) {
                    if allExpanded {
                        expandedSections.removeAll()
                    } else {
                        expandedSections = Set(activeSectionIDs)
                    }
                }
            }
        }
        .accordionFilter($filterText)
        .task {
            guard !didLoadSecrets else { return }
            didLoadSecrets = true
            customClaudeToken = await CredentialStore.shared.customClaudeToken()
            for provider in Self.keyedProviders {
                apiKeys[provider] = await CredentialStore.shared.apiKey(for: provider)
            }
            alertsAllowed = await NotificationService.shared.alertsAllowed()
        }
    }

    private var configuredKeysCount: Int {
        let keyed = apiKeys.values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        let claude = customClaudeToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : 1
        return keyed + claude
    }

    private var livePreviewCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(localized("Menu Bar Preview"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text(prefs.menuBarScope.title)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    if let primary = prefs.primaryProvider {
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                        Label(primary.displayName, systemImage: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            Image(nsImage: AIQuotaMenuBarRenderer.image(mode: prefs.displayMode, columns: AIQuotaMenuBarRenderer.currentColumns()))
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private var providersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    runAutoDetect()
                } label: {
                    Label(
                        isDetecting ? localized("Scanning locally…") : localized("Auto-Detect Providers"),
                        systemImage: "sparkle.magnifyingglass"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isDetecting)

                if let detectionMessage {
                    Text(detectionMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.bottom, 2)

            Divider()

            ForEach(prefs.providerOrder) { provider in
                ProviderToggleRow(provider: provider)
                    .reorderable(
                        scope: "aiquota-provider",
                        id: provider.id,
                        orderedIDs: prefs.providerOrder.map(\.id)
                    ) { moving, target in
                        guard let movingProvider = ProviderType.allCases.first(where: { $0.id == moving }),
                              let targetProvider = ProviderType.allCases.first(where: { $0.id == target }) else { return }
                        withAnimation(.snappy) {
                            prefs.moveProvider(movingProvider, onto: targetProvider)
                        }
                    }
            }
        }
    }

    private var menuBarSection: some View {
        let multiWindowProviders = prefs.enabledProviders.filter { quota.status(for: $0).windows.count > 1 }

        return VStack(alignment: .leading, spacing: 10) {
            HubToggleRow(title: localized("Show in menu bar"), isOn: $prefs.showInMenuBar)
            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(localized("Menu Bar Scope"))
                        .font(.system(size: 12.5))
                    Text(localized("Keep the menu bar compact by showing only your Primary Model or highest active usage."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $prefs.menuBarScope) {
                    ForEach(MenuBarScope.allCases) { scope in
                        Label(scope.title, systemImage: scope.systemImage).tag(scope)
                    }
                }
                .labelsHidden()
                .frame(width: 220)
                .disabled(!prefs.showInMenuBar)
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(localized("Primary Model"))
                        .font(.system(size: 12.5))
                    Text(localized("Pinned first in the menu bar, popover, and Dynamic Notch."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: Binding<String>(
                    get: { prefs.primaryProvider?.id ?? "" },
                    set: { newID in
                        if newID.isEmpty {
                            prefs.setPrimaryProvider(nil)
                        } else if let provider = ProviderType.allCases.first(where: { $0.id == newID }) {
                            prefs.setPrimaryProvider(provider)
                        }
                    }
                )) {
                    Text(localized("Automatic")).tag("")
                    ForEach(prefs.enabledProviders) { provider in
                        Text(provider.displayName).tag(provider.id)
                    }
                }
                .labelsHidden()
                .frame(width: 220)
            }

            if !multiWindowProviders.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(localized("Default Model / Window per Provider"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(localized("Choose which quota pool or model window drives the headline percentage."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(multiWindowProviders) { provider in
                        let windows = quota.status(for: provider).windows
                        HStack(spacing: 8) {
                            BrandTile(provider: provider, size: 20)
                            Text(provider.displayName)
                                .font(.system(size: 12.5))
                                .lineLimit(1)
                            Spacer()
                            Picker("", selection: Binding<String>(
                                get: { prefs.preferredWindowID(for: provider) ?? "" },
                                set: { newID in
                                    prefs.setPreferredWindowID(newID.isEmpty ? nil : newID, for: provider)
                                }
                            )) {
                                Text(localized("Automatic")).tag("")
                                ForEach(windows) { window in
                                    Text(window.name).tag(window.id)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 220)
                        }
                    }
                }
            }

            Divider()

            HStack {
                Text(localized("Style"))
                    .font(.system(size: 12.5))
                Spacer()
                Picker("", selection: $prefs.displayMode) {
                    ForEach(MenuBarDisplayMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.systemImage).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 220)
                .disabled(!prefs.showInMenuBar)
            }

            Divider()

            HubToggleRow(
                title: localized("Alert colors"),
                subtitle: localized("Highlights in orange and red when usage exceeds warning/critical thresholds or provider fails."),
                isOn: $prefs.alertColors
            )
            .disabled(!prefs.showInMenuBar)
        }
    }

    private var refreshSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(localized("Refresh every"))
                        .font(.system(size: 12.5))
                    Text(localized("Frequency of automatic background queries."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $prefs.refreshInterval) {
                    ForEach(prefs.availableIntervals, id: \.seconds) { interval in
                        Text(interval.label).tag(interval.seconds)
                    }
                }
                .labelsHidden()
                .frame(width: 160)
            }

            Divider()

            HubToggleRow(
                title: localized("Battery Saver (Low Power Mode)"),
                subtitle: localized("Automatically halves polling frequency and pauses background CLI probes while macOS Low Power Mode is active."),
                isOn: $prefs.batterySaverEnabled
            )

            Divider()

            HStack {
                Text(localized("CLI Sessions"))
                    .font(.system(size: 12.5))
                Spacer()
                Button {
                    isRescanning = true
                    Task {
                        _ = await CredentialStore.shared.resyncClaude()
                        await QuotaManager.shared.refreshAll(force: true)
                        try? await Task.sleep(for: .seconds(0.6))
                        isRescanning = false
                    }
                } label: {
                    Text(isRescanning ? localized("Checking…") : localized("Rescan"))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isRescanning)
            }

            Text(localized("MonoHub reads sessions already opened by Claude Code, Codex, Copilot, Cursor, Kimi, and agy without consuming tokens. All background work runs on Apple Silicon Efficiency Cores and suspends automatically when the display sleeps or locks."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var alertsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HubToggleRow(
                title: localized("Enable quota alerts"),
                subtitle: localized("Deliver native macOS notifications for thresholds, burn rate, and quota resets."),
                isOn: Binding(
                    get: { prefs.notificationsEnabled },
                    set: { isOn in
                        prefs.notificationsEnabled = isOn
                        guard isOn else { return }
                        Task {
                            await NotificationService.shared.requestAuthorization()
                            alertsAllowed = await NotificationService.shared.alertsAllowed()
                        }
                    }
                )
            )

            if prefs.notificationsEnabled {
                Divider()

                HStack {
                    Text(localized("Warning threshold"))
                        .font(.system(size: 12.5))
                    Spacer()
                    HStack(spacing: 10) {
                        Slider(value: $prefs.warningThreshold, in: 50...90, step: 5)
                            .frame(width: 180)
                        StatusBadge("\(Int(prefs.warningThreshold))%", color: thresholdColor(prefs.warningThreshold))
                    }
                }

                HStack {
                    Text(localized("Critical threshold"))
                        .font(.system(size: 12.5))
                    Spacer()
                    HStack(spacing: 10) {
                        Slider(
                            value: $prefs.criticalThreshold,
                            in: min(95, prefs.warningThreshold + 5)...100,
                            step: 5
                        )
                        .frame(width: 180)
                        StatusBadge("\(Int(prefs.criticalThreshold))%", color: .red)
                    }
                }

                Divider()

                HubToggleRow(
                    title: localized("Warning alerts"),
                    subtitle: localized("Notify when usage reaches the warning threshold."),
                    isOn: $prefs.notifyOnWarning
                )
                HubToggleRow(
                    title: localized("Critical alerts (Time Sensitive)"),
                    subtitle: localized("High-priority alert when usage reaches the critical threshold."),
                    isOn: $prefs.notifyOnCritical
                )
                HubToggleRow(
                    title: localized("Fast burn-rate alerts"),
                    subtitle: localized("Warn early when current pace is projected to hit 100% before reset."),
                    isOn: $prefs.notifyOnPaceWarning
                )
                HubToggleRow(
                    title: localized("Quota renewed alerts"),
                    subtitle: localized("Notify when a depleted session or weekly window resets back to 100%."),
                    isOn: $prefs.notifyOnReset
                )
                HubToggleRow(
                    title: localized("Expiring credits alerts"),
                    subtitle: localized("Remind when banked credits are within 48 hours of expiration."),
                    isOn: $prefs.notifyOnCreditExpiring
                )

                Divider()

                HStack {
                    Button {
                        Task {
                            let sent = await NotificationService.shared.sendTestNotification()
                            alertsAllowed = await NotificationService.shared.alertsAllowed()
                            testAlertStatus = sent ? localized("Test alert sent") : localized("Blocked by macOS")
                            try? await Task.sleep(for: .seconds(2.5))
                            testAlertStatus = nil
                        }
                    } label: {
                        Label(localized("Send Test Alert"), systemImage: "bell.and.waves.left.and.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if let testAlertStatus {
                        Text(testAlertStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if !alertsAllowed {
                    HStack {
                        Label(localized("Notifications disabled in macOS"), systemImage: "bell.slash.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                        Spacer()
                        Button(localized("Open System Settings…")) {
                            PermissionsManager.openSettingsPane("com.apple.Notifications-Settings.extension")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var antigravitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HubToggleRow(
                title: localized("Antigravity quota via agy"),
                subtitle: localized("Queries in the background via CLI when IDE is closed."),
                isOn: $prefs.antigravityCLIEnabled
            )
            Text(AntigravityUsageService.cliExecutable() == nil
                 ? localized("Install agy CLI to read Antigravity quota with IDE closed.")
                 : localized("With IDE closed, runs `agy -p /usage` every 90 s (0 tokens). Paused automatically in Low Power Mode."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var apiKeysSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Self.keyedProviders) { provider in
                let hasValue = !(apiKeys[provider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                HStack(spacing: 10) {
                    BrandTile(provider: provider, size: 22)
                    HStack(spacing: 4) {
                        Text(provider.displayName)
                            .font(.system(size: 12.5))
                            .lineLimit(1)
                        if hasValue {
                            Circle()
                                .fill(.green)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .frame(width: 102, alignment: .leading)

                    SecureField(provider == .codex ? localized("Optional key") : "sk-…", text: Binding(
                        get: { apiKeys[provider] ?? "" },
                        set: { apiKeys[provider] = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)

                    if hasValue {
                        Button {
                            apiKeys[provider] = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help(localized("Clear key"))
                    }
                }
            }
            HStack(spacing: 10) {
                BrandTile(provider: .claude, size: 22)
                HStack(spacing: 4) {
                    Text("Claude")
                        .font(.system(size: 12.5))
                    if !customClaudeToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Circle()
                            .fill(.green)
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(width: 102, alignment: .leading)
                SecureField(localized("sk-ant-oat01-… (1-year token)"), text: $customClaudeToken)
                    .textFieldStyle(.roundedBorder)
                if !customClaudeToken.isEmpty {
                    Button {
                        customClaudeToken = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(localized("Clear key"))
                }
            }
            Divider()
            HStack {
                Text(localized("Run `claude setup-token` in Terminal to generate a 1-year token."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(localized("Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("claude setup-token", forType: .string)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            HStack {
                Spacer()
                Button(action: save) {
                    Label(savedConfirmation ? localized("Saved") : localized("Save Keys"), systemImage: savedConfirmation ? "checkmark" : "lock.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(savedConfirmation ? .green : .accentColor)
                .disabled(savedConfirmation)
            }
        }
    }

    private func runAutoDetect() {
        isDetecting = true
        detectionMessage = nil
        Task(priority: .utility) {
            let detected = await ProviderAutoDetector.detectAll()
            let providers = detected.map(\.provider)
            let newlyEnabled = await MainActor.run {
                prefs.enableDetectedProviders(providers)
            }
            if !newlyEnabled.isEmpty {
                await QuotaManager.shared.refreshAll(force: true)
            }
            await MainActor.run {
                isDetecting = false
                if detected.isEmpty {
                    detectionMessage = localized("No local AI tools detected")
                } else if newlyEnabled.isEmpty {
                    detectionMessage = localized("%d local providers already active", detected.count)
                } else {
                    detectionMessage = localized("Enabled %d new provider(s)", newlyEnabled.count)
                }
            }
        }
    }

    private func save() {
        let claudeToken = customClaudeToken
        let keys = apiKeys
        Task {
            await CredentialStore.shared.setCustomClaudeToken(claudeToken)
            for (provider, key) in keys {
                await CredentialStore.shared.setAPIKey(key, for: provider)
            }
            savedConfirmation = true
            await QuotaManager.shared.refreshAll(force: true)
            try? await Task.sleep(for: .seconds(1.5))
            savedConfirmation = false
        }
    }

    private func thresholdColor(_ value: Double) -> Color {
        if value >= 90 { return .red }
        if value >= 75 { return .orange }
        return .green
    }
}

private struct ProviderToggleRow: View {
    let provider: ProviderType
    @Bindable private var prefs = QuotaPreferencesManager.shared

    var body: some View {
        let isEnabled = prefs.isProviderEnabled(provider)
        let isLastEnabled = isEnabled && prefs.enabledProviders.count == 1
        let isPrimary = prefs.isPrimaryProvider(provider)
        let status = QuotaManager.shared.status(for: provider)

        HStack(spacing: 10) {
            ReorderGrip()
            BrandTile(provider: provider, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(provider.displayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    if isPrimary {
                        Text(localized("Primary"))
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.yellow.opacity(0.18), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                }
                Text(status.authSource)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if isEnabled {
                StatusBadge(status.state.statusBadgeTitle, icon: status.state.statusSymbol, color: status.state.statusBadgeColor)

                Button {
                    withAnimation(.snappy) {
                        prefs.setPrimaryProvider(isPrimary ? nil : provider)
                    }
                } label: {
                    Image(systemName: isPrimary ? "star.fill" : "star")
                        .font(.system(size: 12))
                        .foregroundStyle(isPrimary ? .yellow : .secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help(isPrimary ? localized("Unpin Primary Model") : localized("Set as Primary Model"))
            }
            Toggle(localized("Monitor"), isOn: Binding(
                get: { isEnabled },
                set: { _ in prefs.toggleProvider(provider) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(isLastEnabled)
            .help(isLastEnabled ? localized("At least one provider must remain active") : "")
        }
        .padding(.vertical, 4)
        .contextMenu {
            if isEnabled {
                Button(isPrimary ? localized("Unpin Primary Model") : localized("Set as Primary Model")) {
                    prefs.setPrimaryProvider(isPrimary ? nil : provider)
                }
                if status.windows.count > 1 {
                    Menu(localized("Menu Bar Window")) {
                        let preferred = prefs.preferredWindowID(for: provider)
                        Button {
                            prefs.setPreferredWindowID(nil, for: provider)
                        } label: {
                            if preferred == nil {
                                Label(localized("Automatic"), systemImage: "checkmark")
                            } else {
                                Text(localized("Automatic"))
                            }
                        }
                        Divider()
                        ForEach(status.windows) { window in
                            let isSelected = preferred == window.id || preferred == window.name
                            Button {
                                prefs.setPreferredWindowID(isSelected ? nil : window.id, for: provider)
                            } label: {
                                if isSelected {
                                    Label(window.name, systemImage: "checkmark")
                                } else {
                                    Text(window.name)
                                }
                            }
                        }
                    }
                }
                Divider()
            }
            Button(localized("Move Up")) { prefs.moveProviderUp(provider) }
            Button(localized("Move Down")) { prefs.moveProviderDown(provider) }
        }
    }
}
