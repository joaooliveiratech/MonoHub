import Foundation
import Testing
@testable import MonoHub

@MainActor
@Suite("AI quota provider order")
struct AIQuotaPreferencesTests {
    @Test("Moving a provider reorders the menu bar columns")
    func moveReordersEnabledProviders() {
        let prefs = QuotaPreferencesManager.shared
        let originalOrder = prefs.providerOrder
        let originalEnabled = prefs.enabledProviders
        defer {
            prefs.moveProviders(fromOffsets: IndexSet(integersIn: 0..<originalOrder.count), toOffset: 0)
            while prefs.providerOrder != originalOrder, let target = originalOrder.first(where: { prefs.providerOrder.firstIndex(of: $0) != originalOrder.firstIndex(of: $0) }),
                  let from = prefs.providerOrder.firstIndex(of: target), let to = originalOrder.firstIndex(of: target) {
                prefs.moveProviders(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            }
            for provider in ProviderType.allCases where prefs.isProviderEnabled(provider) != originalEnabled.contains(provider) {
                prefs.toggleProvider(provider)
            }
        }

        if !prefs.isProviderEnabled(.claude) { prefs.toggleProvider(.claude) }
        if !prefs.isProviderEnabled(.codex) { prefs.toggleProvider(.codex) }

        let claude = prefs.providerOrder.firstIndex(of: .claude)!
        let codex = prefs.providerOrder.firstIndex(of: .codex)!
        if claude < codex {
            prefs.moveProviders(fromOffsets: IndexSet(integer: codex), toOffset: claude)
        }

        let enabled = prefs.enabledProviders
        #expect(enabled.firstIndex(of: .codex)! < enabled.firstIndex(of: .claude)!)
        #expect(enabled == prefs.providerOrder.filter { enabled.contains($0) })
    }

    @Test("Primary provider pinning and tiered alert threshold invariants")
    func testPrimaryProviderAndAlertThresholds() {
        let prefs = QuotaPreferencesManager.shared
        let originalPrimary = prefs.primaryProvider
        let originalScope = prefs.menuBarScope
        let originalWarning = prefs.warningThreshold
        let originalCritical = prefs.criticalThreshold
        defer {
            prefs.setPrimaryProvider(originalPrimary)
            prefs.menuBarScope = originalScope
            prefs.warningThreshold = originalWarning
            prefs.criticalThreshold = originalCritical
        }

        prefs.setPrimaryProvider(.antigravity)
        #expect(prefs.isProviderEnabled(.antigravity) == true)
        #expect(prefs.primaryProvider == .antigravity)
        #expect(prefs.resolvedPrimaryProvider == .antigravity)

        prefs.menuBarScope = .primaryOnly
        #expect(AIQuotaMenuBarRenderer.visibleProviders() == [.antigravity])

        prefs.warningThreshold = 90.0
        #expect(prefs.criticalThreshold >= 95.0)
    }

    @Test("Per-provider preferred window selection persists independently for each provider")
    func testPerProviderPreferredWindowSelection() {
        let prefs = QuotaPreferencesManager.shared
        let originalMap = prefs.primaryWindowByProvider
        defer {
            prefs.primaryWindowByProvider = originalMap
        }

        prefs.setPreferredWindowID("gemini-session", for: .antigravity)
        prefs.setPreferredWindowID("Weekly", for: .claude)

        #expect(prefs.preferredWindowID(for: .antigravity) == "gemini-session")
        #expect(prefs.preferredWindowID(for: .claude) == "Weekly")
        #expect(prefs.preferredWindowID(for: .codex) == nil)

        // Clearing one provider leaves the other intact
        prefs.setPreferredWindowID(nil, for: .claude)
        #expect(prefs.preferredWindowID(for: .claude) == nil)
        #expect(prefs.preferredWindowID(for: .antigravity) == "gemini-session")
    }
}
