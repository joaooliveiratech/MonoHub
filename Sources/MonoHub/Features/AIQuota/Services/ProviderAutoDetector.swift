import Foundation

nonisolated struct DetectedProvider: Identifiable, Sendable, Equatable {
    var id: String { provider.id }
    let provider: ProviderType
    let source: String
}

/// 100% offline local scanner inspired by `ai-usagebar detect` and `TokenBar`.
/// Probes only local config files, credential vault entries, environment variables,
/// and running local processes — never touches the network.
nonisolated enum ProviderAutoDetector {
    static func detectAll() async -> [DetectedProvider] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let env = ProcessInfo.processInfo.environment
        var detected: [DetectedProvider] = []

        func fileExists(_ relativePath: String) -> Bool {
            fm.fileExists(atPath: home.appending(path: relativePath).path(percentEncoded: false))
        }

        func envKey(_ names: [String]) -> String? {
            for name in names {
                if let val = env[name]?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty {
                    return "$\(name)"
                }
            }
            return nil
        }

        // 1. Claude Code
        if !(await CredentialStore.shared.customClaudeToken()).isEmpty {
            detected.append(DetectedProvider(provider: .claude, source: "Settings Token"))
        } else if let e = envKey(["CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CODE_TOKEN"]) {
            detected.append(DetectedProvider(provider: .claude, source: e))
        } else if fileExists(".claude/.credentials.json") || fileExists(".claude/credentials.json") || fileExists(".claude/projects") {
            detected.append(DetectedProvider(provider: .claude, source: "~/.claude"))
        }

        // 2. Google Antigravity
        if !ProcessInspector.findLanguageServers().isEmpty {
            detected.append(DetectedProvider(provider: .antigravity, source: "Running IDE"))
        } else if AntigravityUsageService.cliExecutable() != nil {
            detected.append(DetectedProvider(provider: .antigravity, source: "agy CLI"))
        } else if fileExists(".gemini/antigravity-cli") {
            detected.append(DetectedProvider(provider: .antigravity, source: "~/.gemini"))
        }

        // 3. OpenAI Codex
        if !(await CredentialStore.shared.apiKey(for: .codex)).isEmpty {
            detected.append(DetectedProvider(provider: .codex, source: "Saved Key"))
        } else if fileExists(".codex/auth.json") || fileExists(".config/codex/auth.json") {
            detected.append(DetectedProvider(provider: .codex, source: "~/.codex/auth.json"))
        } else if let e = envKey(["CODEX_ACCESS_TOKEN", "OPENAI_API_KEY"]) {
            detected.append(DetectedProvider(provider: .codex, source: e))
        }

        // 4. GitHub Copilot
        if !(await CredentialStore.shared.apiKey(for: .copilot)).isEmpty {
            detected.append(DetectedProvider(provider: .copilot, source: "Saved Key"))
        } else if let e = envKey(["GITHUB_COPILOT_TOKEN", "GITHUB_TOKEN"]) {
            detected.append(DetectedProvider(provider: .copilot, source: e))
        } else if fileExists(".config/github-copilot/apps.json") || fileExists(".config/github-copilot/hosts.json") {
            detected.append(DetectedProvider(provider: .copilot, source: "Copilot Config"))
        } else if fileExists(".config/gh/hosts.yml") {
            detected.append(DetectedProvider(provider: .copilot, source: "gh CLI"))
        }

        // 5. Cursor
        let cursorDB = home.appending(path: "Library/Application Support/Cursor/User/globalStorage/state.vscdb")
        if !(await CredentialStore.shared.apiKey(for: .cursor)).isEmpty {
            detected.append(DetectedProvider(provider: .cursor, source: "Saved Key"))
        } else if let e = envKey(["CURSOR_ACCESS_TOKEN"]) {
            detected.append(DetectedProvider(provider: .cursor, source: e))
        } else if fm.fileExists(atPath: cursorDB.path(percentEncoded: false)) {
            detected.append(DetectedProvider(provider: .cursor, source: "Cursor IDE"))
        } else if fileExists(".cursor/auth.json") {
            detected.append(DetectedProvider(provider: .cursor, source: "~/.cursor/auth.json"))
        }

        // 6. Kimi
        if !(await CredentialStore.shared.apiKey(for: .kimi)).isEmpty {
            detected.append(DetectedProvider(provider: .kimi, source: "Saved Key"))
        } else if fileExists(".kimi-code/credentials/kimi-code.json") || fileExists(".kimi/credentials/kimi-code.json") {
            detected.append(DetectedProvider(provider: .kimi, source: "kimi CLI"))
        } else if let e = envKey(["KIMI_API_KEY"]) {
            detected.append(DetectedProvider(provider: .kimi, source: e))
        }

        // 7. Command Code
        if !(await CredentialStore.shared.apiKey(for: .commandcode)).isEmpty {
            detected.append(DetectedProvider(provider: .commandcode, source: "Saved Key"))
        } else if fileExists(".commandcode/auth.json") || fileExists(".pi/agent/auth.json") {
            detected.append(DetectedProvider(provider: .commandcode, source: "Command Code CLI"))
        } else if let e = envKey(["COMMANDCODE_API_KEY"]) {
            detected.append(DetectedProvider(provider: .commandcode, source: e))
        }

        // 8. CLI-file providers
        if fileExists(".grok/auth.json") || envKey(["SUPERGROK_TOKEN"]) != nil {
            detected.append(DetectedProvider(provider: .supergrok, source: "~/.grok"))
        }
        if fileExists(".bailian/credentials.json") {
            detected.append(DetectedProvider(provider: .modelstudio, source: "~/.bailian"))
        }
        if fileExists(".kiro/credentials.json") {
            detected.append(DetectedProvider(provider: .kiro, source: "~/.kiro"))
        }

        // 9. API-Key providers (vault or env)
        let keyedChecks: [(ProviderType, [String])] = [
            (.openrouter, ["OPENROUTER_API_KEY"]),
            (.grok, ["XAI_MANAGEMENT_KEY"]),
            (.nous, ["NOUS_API_KEY"]),
            (.anthropicApi, ["ANTHROPIC_ADMIN_KEY"]),
            (.deepseek, ["DEEPSEEK_API_KEY"]),
            (.zai, ["ZAI_API_KEY", "Z_AI_API_KEY", "GLM_API_KEY"]),
            (.deepinfra, ["DEEPINFRA_API_KEY"]),
            (.minimax, ["MINIMAX_API_KEY"]),
            (.ollama, ["OLLAMA_API_KEY"]),
            (.kilo, ["KILO_API_KEY"]),
            (.novita, ["NOVITA_API_KEY"]),
            (.moonshot, ["MOONSHOT_API_KEY"]),
            (.orcarouter, ["ORCAROUTER_API_KEY"]),
            (.opencodeGo, ["OPENCODE_GO_API_KEY"])
        ]

        for (provider, envNames) in keyedChecks {
            if !(await CredentialStore.shared.apiKey(for: provider)).isEmpty {
                detected.append(DetectedProvider(provider: provider, source: "Saved Key"))
            } else if let e = envKey(envNames) {
                detected.append(DetectedProvider(provider: provider, source: e))
            }
        }

        return detected
    }
}
