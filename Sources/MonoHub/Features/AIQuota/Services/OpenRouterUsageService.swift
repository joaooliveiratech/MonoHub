import Foundation
import OSLog

actor OpenRouterUsageService {
    static let shared = OpenRouterUsageService()

    private let creditsURL = URL(string: "https://openrouter.ai/api/v1/credits")!
    private let keyInfoURL = URL(string: "https://openrouter.ai/api/v1/auth/key")!

    private init() {}

    func fetchUsage() async -> ProviderStatus {
        guard let apiKey = await resolveKey() else {
            return ProviderStatus(
                provider: .openrouter,
                state: .notFound("API Key Required"),
                planName: "Not Configured",
                authSource: "Settings",
                actionSuggestion: "Enter your OPENROUTER_API_KEY in Settings."
            )
        }

        let request = URLRequest.get(creditsURL, timeout: 10.0, bearer: apiKey, userAgent: AppInfo.userAgent)

        do {
            let (data, http) = try await HTTPClient.shared.data(for: request)

            if http.statusCode == 401 {
                return ProviderStatus(
                    provider: .openrouter,
                    state: .expired("Invalid API Key"),
                    planName: "OpenRouter",
                    actionSuggestion: "Verify your OpenRouter API key in Settings."
                )
            }

            if http.statusCode == 403 || http.statusCode == 404 {
                if let keyStatus = await fetchKeyInfo(apiKey: apiKey) {
                    return keyStatus
                }
            }

            guard http.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let dataObj = json["data"] as? [String: Any] else {
                return ProviderStatus(provider: .openrouter, state: .error("HTTP \(http.statusCode)"), planName: "OpenRouter")
            }

            let totalCredits = FlexibleNumber.double(dataObj["total_credits"]) ?? 0.0
            let totalUsage = FlexibleNumber.double(dataObj["total_usage"]) ?? 0.0
            let balance = max(0.0, totalCredits - totalUsage)

            var windows: [QuotaWindow] = []
            if totalCredits > 0 {
                let usedPct = min(max((totalUsage / totalCredits) * 100.0, 0.0), 100.0)
                windows.append(QuotaWindow(name: "Credits Pool", usedPercent: usedPct))
            }

            let providerBalance = ProviderBalance(
                amount: balance,
                currency: "USD",
                lines: [
                    .init(label: "Total Purchased", amount: totalCredits),
                    .init(label: "Total Spent", amount: totalUsage)
                ]
            )

            let peak = windows.map(\.effectiveUsedPercent).max() ?? 0.0
            return ProviderStatus(
                provider: .openrouter,
                state: ProviderStatus.nearLimitState(peak: peak),
                planName: totalCredits > 0 ? "Credits Account" : "Pay-As-You-Go",
                authSource: "API Key",
                windows: windows,
                balance: providerBalance,
                lastUpdated: Date()
            )
        } catch {
            return ProviderStatus(provider: .openrouter, state: .error(error.localizedDescription), planName: "OpenRouter")
        }
    }

    private func fetchKeyInfo(apiKey: String) async -> ProviderStatus? {
        let request = URLRequest.get(keyInfoURL, timeout: 10.0, bearer: apiKey, userAgent: AppInfo.userAgent)
        guard let (data, http) = try? await HTTPClient.shared.data(for: request),
              http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = json["data"] as? [String: Any] else {
            return nil
        }

        let usage = FlexibleNumber.double(dataObj["usage"]) ?? 0.0
        let limit = FlexibleNumber.double(dataObj["limit"])
        let remaining = FlexibleNumber.double(dataObj["limit_remaining"]) ?? limit.map { max(0, $0 - usage) }
        let isFreeTier = dataObj["is_free_tier"] as? Bool ?? false

        var windows: [QuotaWindow] = []
        if let limit, limit > 0 {
            let pct = min(max((usage / limit) * 100.0, 0.0), 100.0)
            windows.append(QuotaWindow(name: "Key Limit", usedPercent: pct))
        }

        let balance = remaining.map {
            ProviderBalance(
                amount: $0,
                currency: "USD",
                lines: [.init(label: "Key Usage", amount: usage)]
            )
        }

        let peak = windows.map(\.effectiveUsedPercent).max() ?? 0.0
        return ProviderStatus(
            provider: .openrouter,
            state: ProviderStatus.nearLimitState(peak: peak),
            planName: isFreeTier ? "OpenRouter Free" : "Provisioned Key",
            authSource: "API Key",
            windows: windows,
            balance: balance,
            lastUpdated: Date()
        )
    }

    private func resolveKey() async -> String? {
        let stored = await CredentialStore.shared.apiKey(for: .openrouter)
        if !stored.isEmpty {
            return stored
        }
        if let env = ProcessInfo.processInfo.environment["OPENROUTER_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty {
            return env
        }
        return nil
    }
}
