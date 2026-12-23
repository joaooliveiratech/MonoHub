import Foundation
import UserNotifications
import OSLog

nonisolated struct AlertPolicy: Sendable, Equatable {
    let enabled: Bool
    let warningThreshold: Double
    let criticalThreshold: Double
    let notifyOnWarning: Bool
    let notifyOnCritical: Bool
    let notifyOnReset: Bool
    let notifyOnPaceWarning: Bool
    let notifyOnCreditExpiring: Bool
}

actor NotificationService {
    static let shared = NotificationService()

    private static let warningCooldown: TimeInterval = 3600
    private static let criticalCooldown: TimeInterval = 1800
    private static let paceCooldown: TimeInterval = 7200
    private static let creditCooldown: TimeInterval = 86_400

    private let center = UNUserNotificationCenter.current()
    /// Maps notification tracking key -> exact expiration Date of its cooldown (fixes 24h credit purge bug).
    private var cooldownUntil: [String: Date] = [:]

    private init() {}

    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            Log.system.notice(
                "notifications are switched off for this app: \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }

    func alertsAllowed() async -> Bool {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus == .authorized && settings.alertSetting == .enabled
    }

    func notifyIfNeeded(statuses: [ProviderStatus], policy: AlertPolicy) async {
        guard policy.enabled else { return }
        let now = Date()

        for status in statuses {
            for window in status.windows {
                let percent = window.effectiveUsedPercent

                // 1. Critical threshold alert (time-sensitive)
                if policy.notifyOnCritical && percent >= policy.criticalThreshold {
                    let key = trackingKey(kind: "critical", status: status, window: window, threshold: policy.criticalThreshold)
                    if canFire(key: key, now: now) {
                        cooldownUntil[key] = now.addingTimeInterval(Self.criticalCooldown)
                        await postThresholdAlert(status: status, window: window, isCritical: true)
                    }
                } else if policy.notifyOnWarning && percent >= policy.warningThreshold {
                    // 2. Warning threshold alert
                    let key = trackingKey(kind: "warning", status: status, window: window, threshold: policy.warningThreshold)
                    if canFire(key: key, now: now) {
                        cooldownUntil[key] = now.addingTimeInterval(Self.warningCooldown)
                        await postThresholdAlert(status: status, window: window, isCritical: false)
                    }
                } else if policy.notifyOnPaceWarning,
                          percent >= 40.0,
                          let pacing = window.pacing,
                          pacing.pace == .ahead,
                          let note = pacing.paceNote,
                          note.hasPrefix("Limit in") {
                    // 3. Predictive burn-rate alert before hitting warning threshold
                    let key = trackingKey(kind: "pace", status: status, window: window, threshold: 0)
                    if canFire(key: key, now: now) {
                        cooldownUntil[key] = now.addingTimeInterval(Self.paceCooldown)
                        await postPaceAlert(status: status, window: window, note: note)
                    }
                }
            }

            if policy.notifyOnCreditExpiring {
                for credit in status.bankedCredits where credit.isExpiringSoon {
                    let key = "\(status.provider.id)|credit|\(credit.id)"
                    if canFire(key: key, now: now) {
                        cooldownUntil[key] = now.addingTimeInterval(Self.creditCooldown)
                        await postCreditExpiring(status: status, credit: credit)
                    }
                }
            }
        }

        // Prune only expired cooldowns, preserving 24h credit cooldowns intact
        cooldownUntil = cooldownUntil.filter { $0.value > now }
    }

    func sendTestNotification() async -> Bool {
        let allowed = await alertsAllowed()
        if !allowed {
            let granted = await requestAuthorization()
            guard granted else { return false }
        }
        let content = UNMutableNotificationContent()
        content.title = localized("AI Quotas alerts active")
        content.body = localized("MonoHub will notify you when quotas reach your warning or critical thresholds.")
        content.sound = .default
        content.interruptionLevel = .active

        let request = UNNotificationRequest(
            identifier: "monohub.aiquota.test.\(Int(Date().timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        do {
            try await center.add(request)
            return true
        } catch {
            Log.system.error("test notification delivery failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func canFire(key: String, now: Date) -> Bool {
        if let until = cooldownUntil[key], until > now {
            return false
        }
        return true
    }

    private func postCreditExpiring(status: ProviderStatus, credit: BankedCredit) async {
        let content = UNMutableNotificationContent()
        content.title = "\(status.provider.displayName) credit expiring soon"
        if let expiresAt = credit.expiresAt {
            let hours = max(1, Int(expiresAt.timeIntervalSince(Date())) / 3600)
            content.body = "\(credit.label) will expire in ~\(hours)h. Use it before reset!"
        } else {
            content.body = "\(credit.label) is expiring soon."
        }
        content.sound = .default
        content.interruptionLevel = .active

        let identifier = "monohub.aiquota.credit.\(status.provider.id).\(credit.id)"
        do {
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
        } catch {
            Log.system.error("credit notification delivery failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func trackingKey(kind: String, status: ProviderStatus, window: QuotaWindow, threshold: Double) -> String {
        let reset = window.resetsAt.map { "\(Int(($0.timeIntervalSince1970 / 60.0).rounded()) * 60)" }
            ?? window.resetAfterSeconds.map { "secs_\($0)" }
            ?? "continuous"
        return "\(kind)|\(status.provider.id)|\(window.name)|\(reset)|\(Int(threshold))"
    }

    private func postThresholdAlert(status: ProviderStatus, window: QuotaWindow, isCritical: Bool) async {
        let percent = Int(window.effectiveUsedPercent.rounded())
        let content = UNMutableNotificationContent()
        content.title = isCritical
            ? "\(status.provider.displayName) critical limit (\(percent)%)"
            : "\(status.provider.displayName) near limit (\(percent)%)"
        content.body = "\(window.name) is at \(percent)%. \(window.formattedReset())."
        content.sound = .default
        content.interruptionLevel = isCritical ? .timeSensitive : .active

        let level = isCritical ? "critical" : "warning"
        let identifier = "monohub.aiquota.\(level).\(status.provider.id).\(window.name)"
        do {
            try await center.add(
                UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            )
        } catch {
            Log.system.error("notification delivery failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func postPaceAlert(status: ProviderStatus, window: QuotaWindow, note: String) async {
        let percent = Int(window.effectiveUsedPercent.rounded())
        let content = UNMutableNotificationContent()
        content.title = "\(status.provider.displayName) high burn rate (\(percent)%)"
        content.body = "\(window.name) is pacing ahead: \(note). \(window.formattedReset())."
        content.sound = .default
        content.interruptionLevel = .active

        let identifier = "monohub.aiquota.pace.\(status.provider.id).\(window.name)"
        do {
            try await center.add(
                UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            )
        } catch {
            Log.system.error("pace notification delivery failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func notifyReset(status: ProviderStatus, window: QuotaWindow) async {
        let content = UNMutableNotificationContent()
        content.title = "\(status.provider.displayName) quota renewed"
        content.body = "\(window.name) has reset and is back at 100% capacity."
        content.sound = .default
        content.interruptionLevel = .active

        let identifier = "monohub.aiquota.reset.\(status.provider.id).\(window.name)"
        do {
            try await center.add(
                UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            )
            Log.quota.notice("delivered reset notification for \(status.provider.id, privacy: .public) - \(window.name, privacy: .public)")
        } catch {
            Log.system.error("reset notification delivery failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
