import Foundation
import OSLog

actor AnthropicAdminUsageService {
    static let shared = AnthropicAdminUsageService()

    private init() {}

    func fetchUsage() async -> ProviderStatus {
        guard let key = await resolveKey() else {
            return ProviderStatus(
                provider: .anthropicApi,
                state: .notFound("Admin Key Required"),
                planName: "Not Configured",
                authSource: "Settings",
                actionSuggestion: "Enter an ANTHROPIC_ADMIN_KEY in Settings."
            )
        }

        var components = URLComponents(string: "https://api.anthropic.com/v1/organizations/cost_report")!
        components.queryItems = [
            URLQueryItem(name: "starting_at", value: Self.startOfCurrentMonthRFC3339()),
            URLQueryItem(name: "bucket_width", value: "1d")
        ]
        guard let url = components.url else {
            return ProviderStatus(provider: .anthropicApi, state: .error("Invalid URL"), planName: "Console Admin")
        }

        var request = URLRequest.get(url, timeout: 10.0, userAgent: AppInfo.userAgent)
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        do {
            let (data, http) = try await HTTPClient.shared.data(for: request)

            if http.statusCode == 401 || http.statusCode == 403 {
                return ProviderStatus(
                    provider: .anthropicApi,
                    state: .expired("Invalid Admin Key"),
                    planName: "Console Admin",
                    actionSuggestion: "Verify your Anthropic Admin Key in Settings."
                )
            }

            guard http.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let buckets = json["data"] as? [[String: Any]] else {
                return ProviderStatus(provider: .anthropicApi, state: .error("HTTP \(http.statusCode)"), planName: "Console Admin")
            }

            var monthSpend: Double = 0.0
            for bucket in buckets {
                if let results = bucket["results"] as? [[String: Any]] {
                    for line in results {
                        if let amount = FlexibleNumber.double(line["amount"]) {
                            monthSpend += amount
                        }
                    }
                } else if let amount = FlexibleNumber.double(bucket["amount"]) {
                    monthSpend += amount
                }
            }

            let providerBalance = ProviderBalance(
                amount: monthSpend,
                currency: "USD",
                lines: [.init(label: "Month-to-Date Spend", amount: monthSpend)]
            )

            return ProviderStatus(
                provider: .anthropicApi,
                state: .healthy,
                planName: "Organization Admin",
                authSource: "Admin Key",
                balance: providerBalance,
                lastUpdated: Date()
            )
        } catch {
            return ProviderStatus(provider: .anthropicApi, state: .error(error.localizedDescription), planName: "Console Admin")
        }
    }

    private func resolveKey() async -> String? {
        let stored = await CredentialStore.shared.apiKey(for: .anthropicApi)
        if !stored.isEmpty {
            return stored
        }
        if let env = ProcessInfo.processInfo.environment["ANTHROPIC_ADMIN_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty {
            return env
        }
        return Keychain.read(service: "com.joaooliveiratech.monohub.anthropic_api")?.secret
    }

    private nonisolated static func startOfCurrentMonthRFC3339(now: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let comps = calendar.dateComponents([.year, .month], from: now)
        let start = calendar.date(from: comps) ?? now
        return start.formatted(.iso8601)
    }
}
