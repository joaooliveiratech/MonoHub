import Foundation
import OSLog

actor CopilotUsageService {
    static let shared = CopilotUsageService()

    private let copilotInternalURL = URL(string: "https://api.github.com/copilot_internal/user")!
    private let rateLimitURL = URL(string: "https://api.github.com/rate_limit")!
    private let userURL = URL(string: "https://api.github.com/user")!

    private struct ResolvedToken: Sendable {
        let value: String
        let source: String
    }

    private init() {}

    func fetchUsage() async -> ProviderStatus {
        guard let token = await resolveToken() else {
            return ProviderStatus(
                provider: .copilot,
                state: .notFound("GitHub Token Required"),
                planName: "Not Configured",
                authSource: "Settings",
                actionSuggestion: "Run `gh auth login --web` or add a GitHub token in Settings › API Keys."
            )
        }

        // 1. Prefer the real GitHub Copilot entitlement/quota endpoint
        if let copilotStatus = await fetchCopilotEntitlements(token: token) {
            return copilotStatus
        }

        // 2. Fallback to GitHub REST API rate_limit for PATs without Copilot internal scope
        var userRequest = URLRequest.get(userURL, timeout: 10.0, bearer: token.value, userAgent: AppInfo.userAgent)
        userRequest.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        userRequest.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        do {
            let (userData, userHttp) = try await HTTPClient.shared.data(for: userRequest)

            if userHttp.statusCode == 401 || userHttp.statusCode == 403 {
                return ProviderStatus(
                    provider: .copilot,
                    state: .expired("Token Expired"),
                    planName: "GitHub",
                    authSource: token.source,
                    actionSuggestion: "Your GitHub token is invalid or expired. Update it in Settings."
                )
            }

            guard userHttp.statusCode == 200 else {
                return ProviderStatus(
                    provider: .copilot,
                    state: .error("HTTP \(userHttp.statusCode)"),
                    planName: "GitHub",
                    authSource: token.source
                )
            }

            let userJson = (try? JSONSerialization.jsonObject(with: userData)) as? [String: Any]
            let planObj = userJson?["plan"] as? [String: Any]
            let planNameRaw = (planObj?["name"] as? String)?.capitalized ?? "Developer"
            let planName = "GitHub \(planNameRaw)"

            var rateRequest = URLRequest.get(rateLimitURL, timeout: 10.0, bearer: token.value, userAgent: AppInfo.userAgent)
            rateRequest.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            rateRequest.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

            let (rateData, rateHttp) = try await HTTPClient.shared.data(for: rateRequest)
            guard rateHttp.statusCode == 200,
                  let rateJson = (try? JSONSerialization.jsonObject(with: rateData)) as? [String: Any],
                  let resources = rateJson["resources"] as? [String: Any] else {
                return ProviderStatus(
                    provider: .copilot,
                    state: .healthy,
                    planName: planName,
                    authSource: token.source,
                    lastUpdated: Date()
                )
            }

            var windows: [QuotaWindow] = []

            if let core = resources["core"] as? [String: Any] {
                let limit = (core["limit"] as? NSNumber)?.doubleValue ?? 5000.0
                let remaining = (core["remaining"] as? NSNumber)?.doubleValue ?? limit
                let resetEpoch = (core["reset"] as? NSNumber)?.doubleValue ?? 0.0
                let resetsAt = resetEpoch > 0 ? Date(timeIntervalSince1970: resetEpoch) : nil
                let used = max(0.0, limit - remaining)
                let pct = limit > 0 ? (used / limit) * 100.0 : 0.0
                windows.append(QuotaWindow(name: "REST API Quota", usedPercent: pct, resetsAt: resetsAt, limitWindowSeconds: 3600))
            }

            if let search = resources["search"] as? [String: Any] {
                let limit = (search["limit"] as? NSNumber)?.doubleValue ?? 30.0
                let remaining = (search["remaining"] as? NSNumber)?.doubleValue ?? limit
                let resetEpoch = (search["reset"] as? NSNumber)?.doubleValue ?? 0.0
                let resetsAt = resetEpoch > 0 ? Date(timeIntervalSince1970: resetEpoch) : nil
                let used = max(0.0, limit - remaining)
                let pct = limit > 0 ? (used / limit) * 100.0 : 0.0
                windows.append(QuotaWindow(name: "Search API Quota", usedPercent: pct, resetsAt: resetsAt, limitWindowSeconds: 60))
            }

            let peak = windows.map(\.effectiveUsedPercent).max() ?? 0.0
            return ProviderStatus(
                provider: .copilot,
                state: ProviderStatus.nearLimitState(peak: peak),
                planName: planName,
                authSource: "\(token.source) (REST)",
                windows: windows,
                lastUpdated: Date()
            )
        } catch {
            return ProviderStatus(
                provider: .copilot,
                state: .error(error.localizedDescription),
                planName: "GitHub",
                authSource: token.source
            )
        }
    }

    private func fetchCopilotEntitlements(token: ResolvedToken) async -> ProviderStatus? {
        var request = URLRequest.get(copilotInternalURL, timeout: 8.0, userAgent: AppInfo.userAgent)
        request.setValue("token \(token.value)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("vscode/1.100.0", forHTTPHeaderField: "Editor-Version")
        request.setValue("copilot-chat/0.30.0", forHTTPHeaderField: "Editor-Plugin-Version")

        guard let (data, http) = try? await HTTPClient.shared.data(for: request),
              http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let planRaw = (json["copilot_plan"] as? String) ?? (json["access_type_sku"] as? String) ?? "Pro"
        let planName = "Copilot \(planRaw.replacingOccurrences(of: "_", with: " ").capitalized)"
        let resetDate = ISO8601.date(from: json["quota_reset_date"] as? String)
            ?? ISO8601.date(from: json["quota_reset_date_utc"] as? String)

        var windows: [QuotaWindow] = []
        if let snapshots = json["quota_snapshots"] as? [String: Any] {
            let order: [(key: String, name: String)] = [
                ("premium_interactions", "Premium Requests"),
                ("chat", "Copilot Chat"),
                ("completions", "Code Completions")
            ]
            for entry in order {
                guard let snap = snapshots[entry.key] as? [String: Any] else { continue }
                if snap["unlimited"] as? Bool == true { continue }
                if let remainingPct = FlexibleNumber.double(snap["percent_remaining"]) {
                    let usedPct = (100.0 - remainingPct).clamped(to: 0.0...100.0)
                    windows.append(QuotaWindow(
                        id: "copilot-\(entry.key)",
                        name: entry.name,
                        usedPercent: usedPct,
                        resetsAt: resetDate,
                        limitWindowSeconds: 30 * 86_400
                    ))
                } else if let entitlement = FlexibleNumber.double(snap["entitlement"]), entitlement > 0,
                          let remaining = FlexibleNumber.double(snap["remaining"]) {
                    let usedPct = ((entitlement - remaining) / entitlement * 100.0).clamped(to: 0.0...100.0)
                    windows.append(QuotaWindow(
                        id: "copilot-\(entry.key)",
                        name: entry.name,
                        usedPercent: usedPct,
                        resetsAt: resetDate,
                        limitWindowSeconds: 30 * 86_400
                    ))
                }
            }
        }

        guard !windows.isEmpty else { return nil }
        let peak = windows.map(\.effectiveUsedPercent).max() ?? 0.0
        return ProviderStatus(
            provider: .copilot,
            state: ProviderStatus.nearLimitState(peak: peak),
            planName: planName,
            authSource: token.source,
            windows: windows,
            lastUpdated: Date()
        )
    }

    private func resolveToken() async -> ResolvedToken? {
        let stored = await CredentialStore.shared.apiKey(for: .copilot)
        if !stored.isEmpty {
            return ResolvedToken(value: stored, source: "Settings")
        }
        let env = ProcessInfo.processInfo.environment
        if let val = env["GITHUB_COPILOT_TOKEN"]?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty {
            return ResolvedToken(value: val, source: "$GITHUB_COPILOT_TOKEN")
        }
        if let val = env["GITHUB_TOKEN"]?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty {
            return ResolvedToken(value: val, source: "$GITHUB_TOKEN")
        }

        let home = FileManager.default.homeDirectoryForCurrentUser
        for relPath in [".config/github-copilot/apps.json", ".config/github-copilot/hosts.json"] {
            let url = home.appending(path: relPath)
            if let data = try? Data(contentsOf: url, options: .mappedIfSafe),
               let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                for (_, value) in json {
                    if let entry = value as? [String: Any],
                       let token = entry["oauth_token"] as? String, !token.isEmpty {
                        return ResolvedToken(value: token, source: url.lastPathComponent)
                    }
                }
            }
        }

        let ghHostsURL = home.appending(path: ".config/gh/hosts.yml")
        if let text = try? String(contentsOf: ghHostsURL, encoding: .utf8),
           let token = Self.parseGHHostsToken(text) {
            return ResolvedToken(value: token, source: "gh CLI")
        }

        return nil
    }

    nonisolated static func parseGHHostsToken(_ yaml: String) -> String? {
        for line in yaml.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("oauth_token:") {
                let raw = trimmed.dropFirst("oauth_token:".count)
                    .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'")))
                if !raw.isEmpty {
                    return raw
                }
            }
        }
        return nil
    }
}
