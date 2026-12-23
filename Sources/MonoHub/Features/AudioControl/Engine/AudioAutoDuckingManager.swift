import Foundation
import Observation

/// Automatically ducks media apps (Spotify, Apple Music, YouTube/browsers, etc.)
/// whenever another application activates the microphone (`isRunningInput == true`),
/// and smoothly restores their volume once the call ends.
@Observable
@MainActor
final class AudioAutoDuckingManager {
    static let shared = AudioAutoDuckingManager()

    var isEnabled: Bool = false {
        didSet {
            guard !isInitializing else { return }
            persistSettings()
            if !isEnabled {
                cancelPendingTasks()
                restoreImmediately()
            } else {
                evaluateSessions(AudioProcessVolumeManager.shared.activeSessions)
            }
        }
    }

    /// Target volume multiplier while ducking (e.g., 0.20 = 20% of normal volume).
    var duckingLevel: Float = 0.20 {
        didSet {
            guard !isInitializing else { return }
            let clamped = max(0.05, min(0.80, duckingLevel))
            if abs(clamped - duckingLevel) > 0.001 {
                duckingLevel = clamped
                return
            }
            persistSettings()
            if isDuckingActive {
                applyDuckingMultiplier(clamped)
            }
        }
    }

    /// Smooth fade duration in seconds for both ducking down and restoring.
    var fadeDurationSeconds: Double = 0.55 {
        didSet {
            guard !isInitializing else { return }
            let clamped = max(0.1, min(2.0, fadeDurationSeconds))
            if abs(clamped - fadeDurationSeconds) > 0.001 {
                fadeDurationSeconds = clamped
                return
            }
            persistSettings()
        }
    }

    /// Grace period in seconds before restoring volume after mic input stops (avoids rapid pumping).
    var releaseDelaySeconds: Double = 1.2 {
        didSet {
            guard !isInitializing else { return }
            let clamped = max(0.0, min(5.0, releaseDelaySeconds))
            if abs(clamped - releaseDelaySeconds) > 0.001 {
                releaseDelaySeconds = clamped
                return
            }
            persistSettings()
        }
    }

    /// Bundle IDs of media apps eligible for auto-ducking.
    var mediaBundleIDs: [String] = AudioAutoDuckingManager.defaultMediaBundleIDs {
        didSet {
            guard !isInitializing else { return }
            persistSettings()
            if isEnabled {
                evaluateSessions(AudioProcessVolumeManager.shared.activeSessions)
            }
        }
    }

    private(set) var isDuckingActive: Bool = false
    private(set) var currentMultiplier: Float = 1.0
    private(set) var triggeringAppNames: [String] = []
    private(set) var duckedSessionIDs: Set<String> = []

    @ObservationIgnored private var isInitializing = true
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    @ObservationIgnored private var releaseTask: Task<Void, Never>?

    static let defaultMediaBundleIDs: [String] = [
        "com.spotify.client",
        "com.apple.Music",
        "com.apple.TV",
        "com.apple.podcasts",
        "com.google.Chrome",
        "com.apple.Safari",
        "company.thebrowser.Browser", // Arc
        "com.brave.Browser",
        "org.mozilla.firefox",
        "com.microsoft.edgemac",
        "org.videolan.vlc",
        "com.colliderli.iina",
        "com.tidal.desktop",
        "com.deezer.deezer-desktop"
    ]

    private static let enabledKey = "MonoHub_AutoDucking_Enabled"
    private static let levelKey = "MonoHub_AutoDucking_Level"
    private static let fadeDurationKey = "MonoHub_AutoDucking_FadeDuration"
    private static let releaseDelayKey = "MonoHub_AutoDucking_ReleaseDelay"
    private static let mediaBundleIDsKey = "MonoHub_AutoDucking_MediaBundleIDs"

    private init() {
        let defaults = UserDefaults.standard
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)
        if defaults.object(forKey: Self.levelKey) != nil {
            self.duckingLevel = max(0.05, min(0.80, defaults.float(forKey: Self.levelKey)))
        }
        if defaults.object(forKey: Self.fadeDurationKey) != nil {
            self.fadeDurationSeconds = max(0.1, min(2.0, defaults.double(forKey: Self.fadeDurationKey)))
        }
        if defaults.object(forKey: Self.releaseDelayKey) != nil {
            self.releaseDelaySeconds = max(0.0, min(5.0, defaults.double(forKey: Self.releaseDelayKey)))
        }
        if let stored = defaults.stringArray(forKey: Self.mediaBundleIDsKey), !stored.isEmpty {
            self.mediaBundleIDs = stored
        }
        isInitializing = false
    }

    func isMediaSession(_ session: AudioAppSession) -> Bool {
        guard !session.isRunningInput else { return false }
        let bid = session.bundleID.lowercased()
        let sid = session.id.lowercased()
        return mediaBundleIDs.contains { entry in
            let target = entry.lowercased()
            return bid == target || sid == target || bid.contains(target)
        }
    }

    func evaluateSessions(_ sessions: [AudioAppSession]) {
        guard isEnabled else {
            if isDuckingActive {
                restoreImmediately()
            }
            return
        }

        let micApps = sessions.filter { $0.isRunningInput }
        let newTriggerNames = micApps.map(\.name).sorted()
        if triggeringAppNames != newTriggerNames {
            triggeringAppNames = newTriggerNames
        }

        let targetMediaSessions = sessions.filter { $0.isRunningOutput && isMediaSession($0) }
        let targetIDs = Set(targetMediaSessions.map(\.id))

        if !micApps.isEmpty {
            releaseTask?.cancel()
            releaseTask = nil

            let previousDucked = duckedSessionIDs
            duckedSessionIDs = targetIDs

            // Clear ducking for any session that is no longer in targetIDs
            for removedID in previousDucked.subtracting(targetIDs) {
                AudioProcessVolumeManager.shared.setDuckingMultiplier(1.0, for: removedID)
            }

            if !isDuckingActive {
                isDuckingActive = true
                if AppInfo.isRunningTests {
                    applyDuckingMultiplier(duckingLevel)
                } else {
                    animateMultiplier(to: duckingLevel)
                }
            } else {
                // Ensure newly started media apps immediately receive the active ducking multiplier
                for newID in targetIDs.subtracting(previousDucked) {
                    AudioProcessVolumeManager.shared.setDuckingMultiplier(currentMultiplier, for: newID)
                }
            }
        } else if isDuckingActive {
            if AppInfo.isRunningTests || releaseDelaySeconds <= 0.01 {
                beginRestore()
            } else if releaseTask == nil {
                let delay = releaseDelaySeconds
                releaseTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled, let self else { return }
                    self.releaseTask = nil
                    let stillHasMic = AudioProcessVolumeManager.shared.activeSessions.contains(where: \.isRunningInput)
                    if !stillHasMic {
                        self.beginRestore()
                    }
                }
            }
        }
    }

    func resetMediaAppsToDefault() {
        mediaBundleIDs = Self.defaultMediaBundleIDs
    }

    func stop() {
        cancelPendingTasks()
        restoreImmediately()
    }

    private func beginRestore() {
        if AppInfo.isRunningTests {
            restoreImmediately()
        } else {
            animateMultiplier(to: 1.0) { [weak self] in
                self?.isDuckingActive = false
                self?.duckedSessionIDs.removeAll()
                AudioProcessVolumeManager.shared.clearAllDuckingMultipliers()
            }
        }
    }

    private func restoreImmediately() {
        isDuckingActive = false
        currentMultiplier = 1.0
        triggeringAppNames = []
        duckedSessionIDs.removeAll()
        AudioProcessVolumeManager.shared.clearAllDuckingMultipliers()
    }

    private func applyDuckingMultiplier(_ multiplier: Float) {
        currentMultiplier = multiplier
        let mixer = AudioProcessVolumeManager.shared
        for id in duckedSessionIDs {
            mixer.setDuckingMultiplier(multiplier, for: id)
        }
    }

    private func animateMultiplier(to target: Float, onComplete: (@MainActor () -> Void)? = nil) {
        fadeTask?.cancel()
        let start = currentMultiplier
        let steps = 12
        let stepInterval = max(0.015, fadeDurationSeconds / Double(steps))

        fadeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for step in 1...steps {
                try? await Task.sleep(for: .seconds(stepInterval))
                guard !Task.isCancelled else { return }
                let t = Float(step) / Float(steps)
                // Smoothstep easing for natural audio fade
                let eased = t * t * (3.0 - 2.0 * t)
                let value = start + (target - start) * eased
                self.applyDuckingMultiplier(value)
            }
            self.fadeTask = nil
            onComplete?()
        }
    }

    private func cancelPendingTasks() {
        fadeTask?.cancel()
        fadeTask = nil
        releaseTask?.cancel()
        releaseTask = nil
    }

    private func persistSettings() {
        guard !AppInfo.isRunningTests else { return }
        let defaults = UserDefaults.standard
        defaults.set(isEnabled, forKey: Self.enabledKey)
        defaults.set(duckingLevel, forKey: Self.levelKey)
        defaults.set(fadeDurationSeconds, forKey: Self.fadeDurationKey)
        defaults.set(releaseDelaySeconds, forKey: Self.releaseDelayKey)
        defaults.set(mediaBundleIDs, forKey: Self.mediaBundleIDsKey)
    }

#if DEBUG
    func resetForTests() {
        cancelPendingTasks()
        isEnabled = false
        duckingLevel = 0.20
        fadeDurationSeconds = 0.55
        releaseDelaySeconds = 1.2
        mediaBundleIDs = Self.defaultMediaBundleIDs
        restoreImmediately()
    }
#endif
}
