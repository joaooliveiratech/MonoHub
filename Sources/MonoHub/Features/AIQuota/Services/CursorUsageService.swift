import Foundation
import OSLog
import SQLite3

actor CursorUsageService {
    static let shared = CursorUsageService()

    private let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36"
    private let url = URL(string: "https://cursor.com/api/usage-summary")!

    private struct ResolvedToken: Sendable {
        let value: String
        let source: String
    }

    private init() {}

    func fetchUsage() async -> ProviderStatus {
        guard let token = await resolveToken() else {
            return ProviderStatus(
                provider: .cursor,
                state: .notFound("Cursor Login Required"),
                planName: "Not Connected",
                authSource: "Local Session",
                actionSuggestion: "Sign in to Cursor IDE or add your Cursor token in Settings."
            )
        }

        let isWorkOSCookie = token.value.contains("%3A%3A") || token.value.contains("::")
        var request = URLRequest.get(
            url,
            timeout: 10.0,
            bearer: isWorkOSCookie ? nil : token.value,
            userAgent: userAgent
        )
        if isWorkOSCookie {
            request.setValue("WorkosCursorSessionToken=\(token.value)", forHTTPHeaderField: "Cookie")
        }

        do {
            let (data, http) = try await HTTPClient.shared.data(for: request)

            if http.statusCode == 401 || http.statusCode == 403 {
                return ProviderStatus(
                    provider: .cursor,
                    state: .expired("Session Expired"),
                    planName: "Cursor",
                    authSource: token.source,
                    actionSuggestion: "Open Cursor IDE to renew your session."
                )
            }

            guard http.statusCode == 200 else {
                return ProviderStatus(
                    provider: .cursor,
                    state: .error("HTTP \(http.statusCode)"),
                    planName: "Cursor",
                    authSource: token.source
                )
            }

            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ProviderStatus(
                    provider: .cursor,
                    state: .error("Invalid Response"),
                    planName: "Cursor",
                    authSource: token.source
                )
            }

            let plan = (json["membershipType"] as? String)?.capitalized ?? "Cursor Pro"
            let resetDate = ISO8601.date(from: json["billingCycleEnd"] as? String)
                ?? ISO8601.date(from: json["startOfMonth"] as? String).map {
                    Calendar.current.date(byAdding: .month, value: 1, to: $0) ?? $0
                }

            var windows: [QuotaWindow] = []

            if let individual = json["individualUsage"] as? [String: Any],
               let planUsage = individual["plan"] as? [String: Any],
               let used = FlexibleNumber.double(planUsage["used"]),
               let limit = FlexibleNumber.double(planUsage["limit"]), limit > 0 {
                let pct = (used / limit) * 100.0
                windows.append(QuotaWindow(
                    id: "cursor-plan",
                    name: "Plan Allowance",
                    usedPercent: pct,
                    resetsAt: resetDate,
                    limitWindowSeconds: 30 * 86_400
                ))
            }

            if windows.isEmpty {
                if let composer = FlexibleNumber.double(json["numRequests"]),
                   let maxRequests = FlexibleNumber.double(json["maxRequestUsage"]), maxRequests > 0 {
                    let used = (composer / maxRequests) * 100.0
                    windows.append(QuotaWindow(
                        id: "cursor-composer",
                        name: "Composer / Fast",
                        usedPercent: used,
                        resetsAt: resetDate,
                        limitWindowSeconds: 30 * 86_400
                    ))
                } else if let gpt4 = json["gpt4"] as? [String: Any],
                          let num = FlexibleNumber.double(gpt4["numRequests"]),
                          let maxReq = FlexibleNumber.double(gpt4["maxRequestUsage"]), maxReq > 0 {
                    let used = (num / maxReq) * 100.0
                    windows.append(QuotaWindow(
                        id: "cursor-fast",
                        name: "Fast Requests",
                        usedPercent: used,
                        resetsAt: resetDate,
                        limitWindowSeconds: 30 * 86_400
                    ))
                }
            }

            var balance: ProviderBalance?
            if let individual = json["individualUsage"] as? [String: Any],
               let onDemand = individual["onDemand"] as? [String: Any],
               let enabled = onDemand["enabled"] as? Bool, enabled,
               let usedCents = FlexibleNumber.double(onDemand["used"]),
               let limitCents = FlexibleNumber.double(onDemand["limit"]), limitCents > 0 {
                let usedDollars = usedCents / 100.0
                let limitDollars = limitCents / 100.0
                balance = ProviderBalance(
                    amount: max(0, limitDollars - usedDollars),
                    currency: "USD",
                    lines: [
                        .init(label: "On-Demand Used", amount: usedDollars),
                        .init(label: "On-Demand Limit", amount: limitDollars)
                    ]
                )
            }

            let peak = windows.map(\.effectiveUsedPercent).max() ?? 0.0
            return ProviderStatus(
                provider: .cursor,
                state: ProviderStatus.nearLimitState(peak: peak),
                planName: plan,
                authSource: token.source,
                windows: windows,
                balance: balance,
                lastUpdated: Date()
            )
        } catch {
            return ProviderStatus(
                provider: .cursor,
                state: .error(error.localizedDescription),
                planName: "Cursor",
                authSource: token.source
            )
        }
    }

    private func resolveToken() async -> ResolvedToken? {
        let stored = await CredentialStore.shared.apiKey(for: .cursor)
        if !stored.isEmpty {
            return ResolvedToken(value: stored, source: "Settings")
        }
        if let env = ProcessInfo.processInfo.environment["CURSOR_ACCESS_TOKEN"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty {
            return ResolvedToken(value: env, source: "$CURSOR_ACCESS_TOKEN")
        }

        let home = FileManager.default.homeDirectoryForCurrentUser

        // Modern macOS Cursor IDE stores access token in SQLite globalStorage/state.vscdb
        let stateDB = home.appending(path: "Library/Application Support/Cursor/User/globalStorage/state.vscdb")
        if let dbToken = Self.readSQLiteToken(at: stateDB), !dbToken.isEmpty {
            return ResolvedToken(value: dbToken, source: "Cursor IDE")
        }

        let authURL = home.appendingPathComponent(".cursor/auth.json")
        if let data = try? Data(contentsOf: authURL, options: .mappedIfSafe),
           let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let token = json["accessToken"] as? String, !token.isEmpty {
            return ResolvedToken(value: token, source: "~/.cursor/auth.json")
        }

        return nil
    }

    private nonisolated static func readSQLiteToken(at url: URL) -> String? {
        let path = url.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return nil }

        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }

        var stmt: OpaquePointer?
        let query = "SELECT value FROM ItemTable WHERE key = 'cursorAuth/accessToken' LIMIT 1;"
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_step(stmt) == SQLITE_ROW, let cString = sqlite3_column_text(stmt, 0) else {
            return nil
        }
        return String(cString: cString).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
