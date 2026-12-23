import AppKit
import AVFoundation
import Foundation
import Observation

enum AudioProfileMicMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case unchanged
    case standard
    case voiceIsolation
    case wideSpectrum

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .unchanged: return localized("Keep Current")
        case .standard: return localized("Standard")
        case .voiceIsolation: return localized("Voice Isolation")
        case .wideSpectrum: return localized("Wide Spectrum")
        }
    }
}

struct AudioProfile: Identifiable, Equatable, Codable, Sendable {
    var id: UUID
    var name: String
    var iconName: String
    var isEnabled: Bool
    /// App bundle IDs that automatically trigger this profile.
    var triggerBundleIDs: [String]
    /// When true, only triggers when one of `triggerBundleIDs` actively captures the microphone (`isRunningInput`).
    var triggerOnlyWhenMicActive: Bool
    /// Optional output device UID to switch to when active.
    var outputDeviceUID: String?
    /// Optional input device UID to select when active.
    var inputDeviceUID: String?
    /// Lock the selected microphone while this profile is active.
    var lockMicrophone: Bool
    /// Desired microphone mode (e.g., Voice Isolation).
    var microphoneMode: AudioProfileMicMode
    /// Optional volume (0.0...1.0) to apply to media apps (Music, Spotify, etc.) while active.
    var mediaAppsVolume: Float?
    /// Optional EQ preset to apply while active.
    var eqPreset: AudioEQPreset?

    init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "person.2.wave.2.fill",
        isEnabled: Bool = false,
        triggerBundleIDs: [String] = [],
        triggerOnlyWhenMicActive: Bool = true,
        outputDeviceUID: String? = nil,
        inputDeviceUID: String? = nil,
        lockMicrophone: Bool = false,
        microphoneMode: AudioProfileMicMode = .unchanged,
        mediaAppsVolume: Float? = nil,
        eqPreset: AudioEQPreset? = nil
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.isEnabled = isEnabled
        self.triggerBundleIDs = triggerBundleIDs
        self.triggerOnlyWhenMicActive = triggerOnlyWhenMicActive
        self.outputDeviceUID = outputDeviceUID
        self.inputDeviceUID = inputDeviceUID
        self.lockMicrophone = lockMicrophone
        self.microphoneMode = microphoneMode
        self.mediaAppsVolume = mediaAppsVolume
        self.eqPreset = eqPreset
    }

    static var defaultProfiles: [AudioProfile] {
        [
            AudioProfile(
                name: "Meeting",
                iconName: "video.fill",
                isEnabled: false,
                triggerBundleIDs: [
                    "us.zoom.xos",
                    "com.microsoft.teams2",
                    "com.microsoft.teams",
                    "com.hnc.Discord",
                    "com.apple.FaceTime",
                    "com.tinyspeck.slackmacgap",
                    "com.cisco.webexmeetingsapp"
                ],
                triggerOnlyWhenMicActive: true,
                outputDeviceUID: nil,
                inputDeviceUID: nil,
                lockMicrophone: true,
                microphoneMode: .voiceIsolation,
                mediaAppsVolume: 0.20,
                eqPreset: .voicePodcast
            ),
            AudioProfile(
                name: "Music & Focus",
                iconName: "headphones",
                isEnabled: false,
                triggerBundleIDs: [
                    "com.spotify.client",
                    "com.apple.Music"
                ],
                triggerOnlyWhenMicActive: false,
                outputDeviceUID: nil,
                inputDeviceUID: nil,
                lockMicrophone: false,
                microphoneMode: .unchanged,
                mediaAppsVolume: nil,
                eqPreset: .bassBoost
            )
        ]
    }
}

private struct AudioProfileRestoreSnapshot {
    let outputDeviceUID: String?
    let inputDeviceUID: String?
    let wasMicrophoneLocked: Bool
    let lockedMicrophoneUID: String?
    let lockedMicrophoneName: String?
    let previousEQEnabled: Bool
    let previousEQPreset: AudioEQPreset
    let previousEQGains: [Float]
    let affectedMediaSessionIDs: Set<String>
}

/// Manages context-aware Audio Profiles that automatically switch output, microphone, lock state,
/// Voice Isolation prompt/mode, EQ preset, and media app volume when specific apps open or start a call.
@Observable
@MainActor
final class AudioProfileManager {
    static let shared = AudioProfileManager()

    var isAutoSwitchingEnabled: Bool = true {
        didSet {
            guard !isInitializing else { return }
            persistSettings()
            if !isAutoSwitchingEnabled, activeProfileWasAutoTriggered {
                deactivateCurrentProfile()
            } else if isAutoSwitchingEnabled {
                evaluateContext()
            }
        }
    }

    private(set) var profiles: [AudioProfile] = AudioProfile.defaultProfiles
    private(set) var activeProfileID: UUID?
    private(set) var activeProfileWasAutoTriggered: Bool = false

    var activeProfile: AudioProfile? {
        guard let activeProfileID else { return nil }
        return profiles.first(where: { $0.id == activeProfileID })
    }

    var hasEnabledAutomaticProfiles: Bool {
        isAutoSwitchingEnabled && profiles.contains { $0.isEnabled && !$0.triggerBundleIDs.isEmpty }
    }

    @ObservationIgnored private var isInitializing = true
    @ObservationIgnored private var restoreSnapshot: AudioProfileRestoreSnapshot?
    @ObservationIgnored private var launchObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var terminateObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var isMonitoring = false

    private static let profilesKey = "MonoHub_AudioProfiles_List"
    private static let autoSwitchingKey = "MonoHub_AudioProfiles_AutoEnabled"

    private init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.autoSwitchingKey) != nil {
            self.isAutoSwitchingEnabled = defaults.bool(forKey: Self.autoSwitchingKey)
        }
        if let data = defaults.data(forKey: Self.profilesKey),
           let decoded = try? JSONDecoder().decode([AudioProfile].self, from: data),
           !decoded.isEmpty {
            self.profiles = decoded
        }
        isInitializing = false
    }

    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        guard !AppInfo.isRunningTests else { return }

        let wsCenter = NSWorkspace.shared.notificationCenter
        launchObserver = wsCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                AudioProfileManager.shared.evaluateContext()
            }
        }
        terminateObserver = wsCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                AudioProfileManager.shared.evaluateContext()
            }
        }
        evaluateContext()
    }

    func stopMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false
        let wsCenter = NSWorkspace.shared.notificationCenter
        if let launchObserver {
            wsCenter.removeObserver(launchObserver)
            self.launchObserver = nil
        }
        if let terminateObserver {
            wsCenter.removeObserver(terminateObserver)
            self.terminateObserver = nil
        }
        if activeProfileWasAutoTriggered {
            deactivateCurrentProfile()
        }
    }

    func addProfile(_ profile: AudioProfile) {
        profiles.append(profile)
        persistProfiles()
    }

    func updateProfile(_ profile: AudioProfile) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[idx] = profile
        persistProfiles()
        if activeProfileID == profile.id && !profile.isEnabled && activeProfileWasAutoTriggered {
            deactivateCurrentProfile()
        } else {
            evaluateContext()
        }
    }

    func deleteProfile(id: UUID) {
        if activeProfileID == id {
            deactivateCurrentProfile()
        }
        profiles.removeAll { $0.id == id }
        persistProfiles()
    }

    func setProfileEnabled(_ enabled: Bool, id: UUID) {
        guard let idx = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[idx].isEnabled = enabled
        persistProfiles()
        evaluateContext()
    }

    func activateProfile(_ profile: AudioProfile, autoTriggered: Bool = false) {
        if activeProfileID == profile.id {
            return
        }
        if activeProfileID != nil {
            deactivateCurrentProfile()
        }

        let devManager = AudioDeviceManager.shared
        let eqEngine = AudioEqualizerEngine.shared
        let mixer = AudioProcessVolumeManager.shared

        // Snapshot current state so we can restore cleanly when the profile ends
        var affectedMediaIDs: Set<String> = []
        if let targetMediaVol = profile.mediaAppsVolume {
            let mediaSessions = mixer.activeSessions.filter {
                $0.isRunningOutput && AudioAutoDuckingManager.shared.isMediaSession($0)
            }
            for session in mediaSessions {
                affectedMediaIDs.insert(session.id)
                mixer.setDuckingMultiplier(targetMediaVol, for: session.id)
            }
        }

        restoreSnapshot = AudioProfileRestoreSnapshot(
            outputDeviceUID: devManager.currentOutputDevice?.uid,
            inputDeviceUID: devManager.currentInputDevice?.uid,
            wasMicrophoneLocked: devManager.isMicrophoneLocked,
            lockedMicrophoneUID: devManager.lockedMicrophoneUID,
            lockedMicrophoneName: devManager.lockedMicrophoneName,
            previousEQEnabled: eqEngine.isEQEnabled,
            previousEQPreset: eqEngine.selectedPreset,
            previousEQGains: eqEngine.bandGainsDB,
            affectedMediaSessionIDs: affectedMediaIDs
        )

        if let outUID = profile.outputDeviceUID,
           let outDev = devManager.availableOutputDevices.first(where: { $0.uid == outUID }) {
            devManager.selectOutputDevice(outDev)
        }

        if let inUID = profile.inputDeviceUID,
           let inDev = devManager.availableInputDevices.first(where: { $0.uid == inUID }) {
            if profile.lockMicrophone {
                devManager.lockMicrophone(to: inDev)
            } else {
                devManager.selectInputDevice(inDev)
            }
        } else if profile.lockMicrophone, let currentIn = devManager.currentInputDevice {
            devManager.lockMicrophone(to: currentIn)
        }

        if let preset = profile.eqPreset {
            eqEngine.selectPreset(preset)
        }

        activeProfileID = profile.id
        activeProfileWasAutoTriggered = autoTriggered
    }

    func deactivateCurrentProfile() {
        guard activeProfileID != nil else { return }
        activeProfileID = nil
        activeProfileWasAutoTriggered = false

        guard let snapshot = restoreSnapshot else { return }
        restoreSnapshot = nil

        let devManager = AudioDeviceManager.shared
        let eqEngine = AudioEqualizerEngine.shared
        let mixer = AudioProcessVolumeManager.shared

        for sessionID in snapshot.affectedMediaSessionIDs {
            mixer.setDuckingMultiplier(1.0, for: sessionID)
        }

        if let prevOutUID = snapshot.outputDeviceUID,
           let prevOut = devManager.availableOutputDevices.first(where: { $0.uid == prevOutUID }) {
            devManager.selectOutputDevice(prevOut)
        }

        if snapshot.wasMicrophoneLocked {
            if let uid = snapshot.lockedMicrophoneUID,
               let dev = devManager.availableInputDevices.first(where: { $0.uid == uid }) {
                devManager.lockMicrophone(to: dev)
            }
        } else {
            devManager.unlockMicrophone()
            if let prevInUID = snapshot.inputDeviceUID,
               let prevIn = devManager.availableInputDevices.first(where: { $0.uid == prevInUID }) {
                devManager.selectInputDevice(prevIn)
            }
        }

        eqEngine.selectedPreset = snapshot.previousEQPreset
        eqEngine.bandGainsDB = snapshot.previousEQGains
        eqEngine.isEQEnabled = snapshot.previousEQEnabled
    }

    func evaluateSessions(_ sessions: [AudioAppSession]) {
        evaluateContext(sessions: sessions, runningBundleIDs: nil)
    }

    func evaluateContext(
        sessions: [AudioAppSession]? = nil,
        runningBundleIDs: Set<String>? = nil
    ) {
        guard isAutoSwitchingEnabled else { return }
        // Don't override a manually activated profile
        if activeProfileID != nil && !activeProfileWasAutoTriggered {
            return
        }

        let currentSessions = sessions ?? AudioProcessVolumeManager.shared.activeSessions
        let runningIDs: Set<String> = runningBundleIDs ?? {
            if AppInfo.isRunningTests {
                return Set(currentSessions.map(\.bundleID).filter { !$0.isEmpty })
            }
            return Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        }()

        let matched = profiles.first { profile in
            guard profile.isEnabled, !profile.triggerBundleIDs.isEmpty else { return false }
            let triggersLower = Set(profile.triggerBundleIDs.map { $0.lowercased() })
            if profile.triggerOnlyWhenMicActive {
                return currentSessions.contains { session in
                    session.isRunningInput && triggersLower.contains(session.bundleID.lowercased())
                }
            } else {
                return runningIDs.contains { triggersLower.contains($0.lowercased()) }
            }
        }

        if let matched {
            if activeProfileID != matched.id {
                activateProfile(matched, autoTriggered: true)
            }
        } else if activeProfileWasAutoTriggered {
            deactivateCurrentProfile()
        }
    }

    private func persistSettings() {
        guard !AppInfo.isRunningTests else { return }
        UserDefaults.standard.set(isAutoSwitchingEnabled, forKey: Self.autoSwitchingKey)
    }

    private func persistProfiles() {
        guard !AppInfo.isRunningTests else { return }
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Self.profilesKey)
        }
    }

#if DEBUG
    func resetForTests() {
        deactivateCurrentProfile()
        isAutoSwitchingEnabled = true
        profiles = AudioProfile.defaultProfiles
    }
#endif
}
