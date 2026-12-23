import Foundation
import Observation

nonisolated enum MenuBarDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case ringValue
    case ringOnly
    case iconStacked
    case labelStacked

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ringValue: return localized("Ring and value")
        case .ringOnly: return localized("Ring only")
        case .iconStacked: return localized("Icon over value")
        case .labelStacked: return localized("Label over value")
        }
    }

    var systemImage: String {
        switch self {
        case .ringValue: "circle.dashed"
        case .ringOnly: "circle"
        case .iconStacked: "rectangle.split.1x2"
        case .labelStacked: "textformat"
        }
    }
}

nonisolated enum MenuBarScope: String, CaseIterable, Identifiable, Sendable {
    case allEnabled
    case primaryOnly
    case highestUsage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allEnabled: return localized("All enabled providers")
        case .primaryOnly: return localized("Primary model only")
        case .highestUsage: return localized("Highest usage (Auto)")
        }
    }

    var shortTitle: String {
        switch self {
        case .allEnabled: return localized("All")
        case .primaryOnly: return localized("Primary")
        case .highestUsage: return localized("Auto Peak")
        }
    }

    var systemImage: String {
        switch self {
        case .allEnabled: "square.grid.2x2"
        case .primaryOnly: "star.fill"
        case .highestUsage: "flame.fill"
        }
    }
}

nonisolated enum DefaultsKey {
    static let refreshInterval = "MonoHub_aiQuota_refresh_interval"
    static let displayMode = "MonoHub_aiQuota_display_mode"
    static let menuBarScope = "MonoHub_aiQuota_menu_bar_scope"
    static let primaryProvider = "MonoHub_aiQuota_primary_provider"
    static let primaryWindowByProvider = "MonoHub_aiQuota_primary_window_by_provider"
    static let enabledProviders = "MonoHub_aiQuota_enabled_providers"
    static let notificationsEnabled = "MonoHub_aiQuota_notifications_enabled"
    static let warningThreshold = "MonoHub_aiQuota_warning_threshold"
    static let criticalThreshold = "MonoHub_aiQuota_critical_threshold"
    static let notifyOnWarning = "MonoHub_aiQuota_notify_on_warning"
    static let notifyOnCritical = "MonoHub_aiQuota_notify_on_critical"
    static let notifyOnReset = "MonoHub_aiQuota_notify_on_reset"
    static let notifyOnPaceWarning = "MonoHub_aiQuota_notify_on_pace_warning"
    static let notifyOnCreditExpiring = "MonoHub_aiQuota_notify_on_credit_expiring"
    static let batterySaverEnabled = "MonoHub_aiQuota_battery_saver_enabled"
    static let antigravityCLIEnabled = "MonoHub_aiQuota_antigravity_cli_enabled"
    static let providerOrder = "MonoHub_aiQuota_provider_order"
    static let alertColors = "MonoHub_aiQuota_alert_colors"
    static let showInMenuBar = "MonoHub_aiQuota_show_in_menu_bar"
}

@MainActor
@Observable
final class QuotaPreferencesManager {
    static let shared = QuotaPreferencesManager()

    private typealias Key = DefaultsKey

    let availableIntervals: [(label: String, seconds: TimeInterval)] = [
        ("1m", 60),
        ("5m", 300),
        ("15m", 900),
        ("30m", 1800)
    ]

    var notificationsEnabled: Bool {
        didSet { defaults.set(notificationsEnabled, forKey: Key.notificationsEnabled) }
    }

    var warningThreshold: Double {
        didSet {
            let clamped = min(max(warningThreshold, 50.0), 90.0)
            if warningThreshold != clamped {
                warningThreshold = clamped
                return
            }
            defaults.set(warningThreshold, forKey: Key.warningThreshold)
            if criticalThreshold < warningThreshold + 5.0 {
                criticalThreshold = min(100.0, warningThreshold + 5.0)
            }
            AIQuotaStatusItemController.shared.updateImage()
        }
    }

    var criticalThreshold: Double {
        didSet {
            let minCritical = min(100.0, warningThreshold + 5.0)
            let clamped = min(max(criticalThreshold, minCritical), 100.0)
            if criticalThreshold != clamped {
                criticalThreshold = clamped
                return
            }
            defaults.set(criticalThreshold, forKey: Key.criticalThreshold)
            AIQuotaStatusItemController.shared.updateImage()
        }
    }

    var notifyOnWarning: Bool {
        didSet { defaults.set(notifyOnWarning, forKey: Key.notifyOnWarning) }
    }

    var notifyOnCritical: Bool {
        didSet { defaults.set(notifyOnCritical, forKey: Key.notifyOnCritical) }
    }

    var notifyOnReset: Bool {
        didSet { defaults.set(notifyOnReset, forKey: Key.notifyOnReset) }
    }

    var notifyOnPaceWarning: Bool {
        didSet { defaults.set(notifyOnPaceWarning, forKey: Key.notifyOnPaceWarning) }
    }

    var notifyOnCreditExpiring: Bool {
        didSet { defaults.set(notifyOnCreditExpiring, forKey: Key.notifyOnCreditExpiring) }
    }

    var batterySaverEnabled: Bool {
        didSet {
            guard batterySaverEnabled != oldValue else { return }
            defaults.set(batterySaverEnabled, forKey: Key.batterySaverEnabled)
            QuotaManager.shared.powerPolicyChanged()
        }
    }

    var refreshInterval: TimeInterval {
        didSet {
            guard refreshInterval != oldValue else { return }
            defaults.set(refreshInterval, forKey: Key.refreshInterval)
            QuotaManager.shared.refreshIntervalChanged(to: refreshInterval)
        }
    }

    var antigravityCLIEnabled: Bool {
        didSet {
            guard antigravityCLIEnabled != oldValue else { return }
            defaults.set(antigravityCLIEnabled, forKey: Key.antigravityCLIEnabled)
            Task { await QuotaManager.shared.refresh(provider: .antigravity, force: true) }
        }
    }

    var displayMode: MenuBarDisplayMode {
        didSet {
            defaults.set(displayMode.rawValue, forKey: Key.displayMode)
            AIQuotaStatusItemController.shared.updateImage()
        }
    }

    var menuBarScope: MenuBarScope {
        didSet {
            defaults.set(menuBarScope.rawValue, forKey: Key.menuBarScope)
            AIQuotaStatusItemController.shared.updateImage()
        }
    }

    var primaryProvider: ProviderType? {
        didSet {
            if let primaryProvider {
                defaults.set(primaryProvider.id, forKey: Key.primaryProvider)
            } else {
                defaults.removeObject(forKey: Key.primaryProvider)
            }
            AIQuotaStatusItemController.shared.updateImage()
        }
    }

    var primaryWindowByProvider: [String: String] {
        didSet {
            defaults.set(primaryWindowByProvider, forKey: Key.primaryWindowByProvider)
            AIQuotaStatusItemController.shared.updateImage()
        }
    }

    var alertColors: Bool {
        didSet {
            defaults.set(alertColors, forKey: Key.alertColors)
            AIQuotaStatusItemController.shared.updateImage()
        }
    }

    var showInMenuBar: Bool {
        didSet {
            defaults.set(showInMenuBar, forKey: Key.showInMenuBar)
            AIQuotaStatusItemController.shared.setVisible(showInMenuBar)
        }
    }

    private(set) var providerOrder: [ProviderType] {
        didSet { defaults.set(providerOrder.map(\.id), forKey: Key.providerOrder) }
    }

    var enabledProviders: [ProviderType] {
        didSet {
            defaults.set(enabledProviders.map(\.id), forKey: Key.enabledProviders)
            if let primary = primaryProvider, !enabledProviders.contains(primary) {
                primaryProvider = enabledProviders.first
            }
            AIQuotaStatusItemController.shared.updateImage()
            if Set(enabledProviders) != Set(oldValue) {
                QuotaManager.shared.enabledProvidersChanged()
            }
        }
    }

    var resolvedPrimaryProvider: ProviderType {
        if let primaryProvider, enabledProviders.contains(primaryProvider) {
            return primaryProvider
        }
        return enabledProviders.first ?? .claude
    }

    var alertPolicy: AlertPolicy {
        AlertPolicy(
            enabled: notificationsEnabled,
            warningThreshold: warningThreshold,
            criticalThreshold: criticalThreshold,
            notifyOnWarning: notifyOnWarning,
            notifyOnCritical: notifyOnCritical,
            notifyOnReset: notifyOnReset,
            notifyOnPaceWarning: notifyOnPaceWarning,
            notifyOnCreditExpiring: notifyOnCreditExpiring
        )
    }

    @ObservationIgnored
    private let defaults = UserDefaults.standard

    private init() {
        let defaults = UserDefaults.standard

        notificationsEnabled = defaults.object(forKey: Key.notificationsEnabled) as? Bool ?? true
        notifyOnWarning = defaults.object(forKey: Key.notifyOnWarning) as? Bool ?? true
        notifyOnCritical = defaults.object(forKey: Key.notifyOnCritical) as? Bool ?? true
        notifyOnReset = defaults.object(forKey: Key.notifyOnReset) as? Bool ?? true
        notifyOnPaceWarning = defaults.object(forKey: Key.notifyOnPaceWarning) as? Bool ?? true
        notifyOnCreditExpiring = defaults.object(forKey: Key.notifyOnCreditExpiring) as? Bool ?? true
        batterySaverEnabled = defaults.object(forKey: Key.batterySaverEnabled) as? Bool ?? true
        antigravityCLIEnabled = defaults.object(forKey: Key.antigravityCLIEnabled) as? Bool ?? true

        let storedWarning = defaults.double(forKey: Key.warningThreshold)
        let resolvedWarning = storedWarning > 0 ? min(max(storedWarning, 50.0), 90.0) : 80.0
        warningThreshold = resolvedWarning

        let storedCritical = defaults.double(forKey: Key.criticalThreshold)
        let minCritical = min(100.0, resolvedWarning + 5.0)
        criticalThreshold = storedCritical > 0 ? min(max(storedCritical, minCritical), 100.0) : max(95.0, minCritical)

        let storedInterval = defaults.double(forKey: Key.refreshInterval)
        refreshInterval = storedInterval > 0 ? storedInterval : 300.0

        displayMode = defaults.string(forKey: Key.displayMode)
            .flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .ringValue

        menuBarScope = defaults.string(forKey: Key.menuBarScope)
            .flatMap(MenuBarScope.init(rawValue:)) ?? .allEnabled

        alertColors = defaults.object(forKey: Key.alertColors) as? Bool ?? true
        showInMenuBar = defaults.object(forKey: Key.showInMenuBar) as? Bool ?? true

        var order = (defaults.stringArray(forKey: Key.providerOrder) ?? [])
            .compactMap { id in ProviderType.allCases.first { $0.id == id } }
        for provider in ProviderType.allCases where !order.contains(provider) {
            order.append(provider)
        }
        providerOrder = order

        let storedProviders = (defaults.stringArray(forKey: Key.enabledProviders) ?? [])
            .compactMap { id in ProviderType.allCases.first { $0.id == id } }
        let enabled = storedProviders.isEmpty ? [.claude, .antigravity] : storedProviders
        let orderedEnabled = order.filter { enabled.contains($0) }
        enabledProviders = orderedEnabled

        if let storedPrimaryID = defaults.string(forKey: Key.primaryProvider),
           let provider = ProviderType.allCases.first(where: { $0.id == storedPrimaryID }),
           orderedEnabled.contains(provider) {
            primaryProvider = provider
        } else {
            primaryProvider = nil
        }

        primaryWindowByProvider = (defaults.dictionary(forKey: Key.primaryWindowByProvider) as? [String: String]) ?? [:]
    }

    func isProviderEnabled(_ provider: ProviderType) -> Bool {
        enabledProviders.contains(provider)
    }

    func isPrimaryProvider(_ provider: ProviderType) -> Bool {
        primaryProvider == provider
    }

    func setPrimaryProvider(_ provider: ProviderType?) {
        if let provider, !enabledProviders.contains(provider) {
            enabledProviders = providerOrder.filter { enabledProviders.contains($0) || $0 == provider }
            Task { await QuotaManager.shared.refresh(provider: provider, force: true) }
        }
        primaryProvider = provider
    }

    func preferredWindowID(for provider: ProviderType) -> String? {
        let value = primaryWindowByProvider[provider.id]
        return (value?.isEmpty == false) ? value : nil
    }

    func setPreferredWindowID(_ windowID: String?, for provider: ProviderType) {
        var copy = primaryWindowByProvider
        if let windowID, !windowID.isEmpty {
            copy[provider.id] = windowID
        } else {
            copy.removeValue(forKey: provider.id)
        }
        primaryWindowByProvider = copy
    }

    @discardableResult
    func enableDetectedProviders(_ providers: [ProviderType]) -> [ProviderType] {
        let newlyEnabled = providers.filter { !enabledProviders.contains($0) }
        guard !newlyEnabled.isEmpty else { return [] }
        let combined = Set(enabledProviders).union(newlyEnabled)
        enabledProviders = providerOrder.filter { combined.contains($0) }
        return newlyEnabled
    }

    func toggleProvider(_ provider: ProviderType) {
        if let index = enabledProviders.firstIndex(of: provider) {
            guard enabledProviders.count > 1 else { return }
            enabledProviders.remove(at: index)
        } else {
            enabledProviders = providerOrder.filter { enabledProviders.contains($0) || $0 == provider }
            Task { await QuotaManager.shared.refresh(provider: provider, force: true) }
        }
    }

    func moveProviders(fromOffsets source: IndexSet, toOffset destination: Int) {
        var reordered = providerOrder
        let moving = source.map { reordered[$0] }
        for index in source.sorted(by: >) {
            reordered.remove(at: index)
        }
        let insertion = destination - source.filter { $0 < destination }.count
        reordered.insert(contentsOf: moving, at: min(max(insertion, 0), reordered.count))
        applyOrder(reordered)
    }

    func moveProvider(_ provider: ProviderType, onto target: ProviderType) {
        applyOrder(providerOrder.moving(provider, onto: target))
    }

    func moveProviderUp(_ provider: ProviderType) {
        shiftProvider(provider, by: -1)
    }

    func moveProviderDown(_ provider: ProviderType) {
        shiftProvider(provider, by: 1)
    }

    private func shiftProvider(_ provider: ProviderType, by step: Int) {
        guard let index = providerOrder.firstIndex(of: provider) else { return }
        let visible = providerOrder.indices.filter { enabledProviders.contains(providerOrder[$0]) || $0 == index }
        guard let position = visible.firstIndex(of: index) else { return }
        let target = position + step
        guard visible.indices.contains(target) else { return }
        var reordered = providerOrder
        reordered.swapAt(index, visible[target])
        applyOrder(reordered)
    }

    private func applyOrder(_ order: [ProviderType]) {
        providerOrder = order
        let enabled = Set(enabledProviders)
        enabledProviders = order.filter { enabled.contains($0) }
    }
}
