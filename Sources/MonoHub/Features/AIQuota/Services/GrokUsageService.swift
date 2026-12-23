import CryptoKit
import Foundation
import OSLog

actor GrokUsageService {
    static let shared = GrokUsageService()

    private let baseURL = "https://management-api.x.ai"
    private var cachedTeamID: (keyHash: String, teamId: String)?

    private init() {}

    private static func hashKey(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func fetchUsage() async -> ProviderStatus {
        guard let key = await resolveKey() else {
            return ProviderStatus(
                provider: .grok,
                state: .notFound("Management Key Required"),
                planName: "Not Configured",
                authSource: "Settings",
                actionSuggestion: "Add your xAI Management Key in Settings."
            )
        }

        let keyHash = Self.hashKey(key)

        do {
            let teamId: String
            if let cached = cachedTeamID, cached.keyHash == keyHash {
                teamId = cached.teamId
            } else {
                let validationURL = URL(string: "\(baseURL)/auth/management-keys/validation")!
                let valReq = URLRequest.get(validationURL, timeout: 10.0, bearer: key, userAgent: AppInfo.userAgent)
                let (data, http) = try await HTTPClient.shared.data(for: valReq)
                if http.statusCode == 401 || http.statusCode == 403 {
                    return ProviderStatus(
                        provider: .grok,
                        state: .expired("Invalid Key"),
                        planName: "xAI Grok",
                        actionSuggestion: "Verify your xAI Management Key in Settings."
                    )
                }
                guard http.statusCode == 200,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let resolvedTeam = json["teamId"] as? String ?? (json["team"] as? [String: Any])?["id"] as? String,
                      !resolvedTeam.isEmpty else {
                    return ProviderStatus(provider: .grok, state: .error("Validation Failed"), planName: "xAI Grok")
                }
                cachedTeamID = (keyHash, resolvedTeam)
                teamId = resolvedTeam
            }

            guard let encodedTeam = teamId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let balanceURL = URL(string: "\(baseURL)/v1/billing/teams/\(encodedTeam)/prepaid/balance") else {
                return ProviderStatus(provider: .grok, state: .error("Invalid Team ID"), planName: "xAI Grok")
            }
            let balReq = URLRequest.get(balanceURL, timeout: 10.0, bearer: key, userAgent: AppInfo.userAgent)

            let (bData, bHttp) = try await HTTPClient.shared.data(for: balReq)
            if bHttp.statusCode == 401 || bHttp.statusCode == 403 {
                cachedTeamID = nil
                return ProviderStatus(
                    provider: .grok,
                    state: .expired("Invalid Key"),
                    planName: "xAI Grok",
                    actionSuggestion: "Verify your xAI Management Key in Settings."
                )
            }
            guard bHttp.statusCode == 200,
                  let bJson = try? JSONSerialization.jsonObject(with: bData) as? [String: Any] else {
                return ProviderStatus(provider: .grok, state: .error("Balance Fetch Failed"), planName: "xAI Grok")
            }

            let balanceVal: Double
            if let direct = FlexibleNumber.double(bJson["balance"]) {
                balanceVal = direct
            } else if let total = bJson["total"] as? [String: Any],
                      let val = FlexibleNumber.double(total["val"]) {
                // xAI billing API may return negative cents or positive dollars
                balanceVal = abs(val)
            } else {
                balanceVal = 0.0
            }

            let providerBalance = ProviderBalance(
                amount: balanceVal,
                currency: "USD",
                lines: [.init(label: "Prepaid Credits", amount: balanceVal)]
            )

            return ProviderStatus(
                provider: .grok,
                state: balanceVal <= 0 ? .warning("No Balance") : .healthy,
                planName: "xAI Management",
                authSource: "Management Key",
                balance: providerBalance,
                lastUpdated: Date()
            )
        } catch {
            return ProviderStatus(provider: .grok, state: .error(error.localizedDescription), planName: "xAI Grok")
        }
    }

    private func resolveKey() async -> String? {
        let stored = await CredentialStore.shared.apiKey(for: .grok)
        if !stored.isEmpty {
            return stored
        }
        if let env = ProcessInfo.processInfo.environment["XAI_MANAGEMENT_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty {
            return env
        }
        return nil
    }
}
