import Foundation

nonisolated enum BatteryPlaybackBehavior: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case pauseAlways
    case pauseBelowThreshold
    case throttleOnBattery
    case keepRunning

    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .pauseAlways: return localized("Pause whenever on battery")
        case .pauseBelowThreshold: return localized("Pause below battery threshold")
        case .throttleOnBattery: return localized("Reduce FPS on battery")
        case .keepRunning: return localized("Keep running on battery")
        }
    }
}

nonisolated enum WallpaperScalingMode: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case fill
    case fit

    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .fill: return localized("Fill Screen (Crop)")
        case .fit: return localized("Fit Screen (Letterbox)")
        }
    }
}

nonisolated struct WallpaperPowerPolicy: Codable, Sendable, Hashable {
    var pauseWhenOccluded: Bool
    var occlusionCoverageThreshold: Double
    var pauseOnlyOccludedDisplay: Bool
    var pauseInLowPowerMode: Bool
    var batteryBehavior: BatteryPlaybackBehavior
    var batteryPauseThresholdPercent: Int
    var pauseOnThermalPressure: Bool
    var pauseOnScreenLockOrSleep: Bool
    var videoPlaybackRate: Double
    var videoScalingMode: WallpaperScalingMode

    init(
        pauseWhenOccluded: Bool = true,
        occlusionCoverageThreshold: Double = 0.85,
        pauseOnlyOccludedDisplay: Bool = true,
        pauseInLowPowerMode: Bool = true,
        batteryBehavior: BatteryPlaybackBehavior = .pauseBelowThreshold,
        batteryPauseThresholdPercent: Int = 30,
        pauseOnThermalPressure: Bool = true,
        pauseOnScreenLockOrSleep: Bool = true,
        videoPlaybackRate: Double = 1.0,
        videoScalingMode: WallpaperScalingMode = .fill
    ) {
        self.pauseWhenOccluded = pauseWhenOccluded
        self.occlusionCoverageThreshold = occlusionCoverageThreshold
        self.pauseOnlyOccludedDisplay = pauseOnlyOccludedDisplay
        self.pauseInLowPowerMode = pauseInLowPowerMode
        self.batteryBehavior = batteryBehavior
        self.batteryPauseThresholdPercent = batteryPauseThresholdPercent
        self.pauseOnThermalPressure = pauseOnThermalPressure
        self.pauseOnScreenLockOrSleep = pauseOnScreenLockOrSleep
        self.videoPlaybackRate = videoPlaybackRate
        self.videoScalingMode = videoScalingMode
    }

    static let `default` = WallpaperPowerPolicy()
}

nonisolated enum WallpaperPauseReason: String, Codable, Sendable, Hashable {
    case playing
    case userPaused
    case screenLocked
    case displayAsleep
    case lowPowerMode
    case onBattery
    case batteryBelowThreshold
    case thermalPressure
    case occludedByWindow

    var isPaused: Bool {
        self != .playing
    }

    @MainActor var label: String {
        switch self {
        case .playing: return localized("Playing")
        case .userPaused: return localized("Paused manually")
        case .screenLocked: return localized("Paused · Screen locked")
        case .displayAsleep: return localized("Paused · Display asleep")
        case .lowPowerMode: return localized("Paused · Low Power Mode")
        case .onBattery: return localized("Paused · On battery")
        case .batteryBelowThreshold: return localized("Paused · Low battery")
        case .thermalPressure: return localized("Paused · Thermal guard")
        case .occludedByWindow: return localized("Paused · Window covering desktop")
        }
    }
}

nonisolated struct PowerEnvironmentSnapshot: Sendable, Hashable {
    var isUserPaused: Bool
    var isScreenLocked: Bool
    var isDisplayAsleep: Bool
    var isLowPowerMode: Bool
    var isOnBattery: Bool
    var batteryPercent: Int
    var thermalState: ProcessInfo.ThermalState
    var occludedDisplayIDs: Set<String>
    var anyDisplayOccluded: Bool

    init(
        isUserPaused: Bool = false,
        isScreenLocked: Bool = false,
        isDisplayAsleep: Bool = false,
        isLowPowerMode: Bool = false,
        isOnBattery: Bool = false,
        batteryPercent: Int = 100,
        thermalState: ProcessInfo.ThermalState = .nominal,
        occludedDisplayIDs: Set<String> = [],
        anyDisplayOccluded: Bool = false
    ) {
        self.isUserPaused = isUserPaused
        self.isScreenLocked = isScreenLocked
        self.isDisplayAsleep = isDisplayAsleep
        self.isLowPowerMode = isLowPowerMode
        self.isOnBattery = isOnBattery
        self.batteryPercent = batteryPercent
        self.thermalState = thermalState
        self.occludedDisplayIDs = occludedDisplayIDs
        self.anyDisplayOccluded = anyDisplayOccluded
    }
}

nonisolated struct DisplayPlaybackDecision: Sendable, Hashable {
    let reason: WallpaperPauseReason
    let effectiveRate: Double
    let effectiveShaderFPS: Int

    var shouldPlay: Bool { !reason.isPaused }
}

nonisolated enum WallpaperPowerEvaluator {
    nonisolated static func evaluate(
        displayID: String,
        policy: WallpaperPowerPolicy,
        snapshot: PowerEnvironmentSnapshot,
        baseShaderFPS: Int
    ) -> DisplayPlaybackDecision {
        if snapshot.isUserPaused {
            return DisplayPlaybackDecision(reason: .userPaused, effectiveRate: 0, effectiveShaderFPS: 0)
        }
        if policy.pauseOnScreenLockOrSleep && snapshot.isDisplayAsleep {
            return DisplayPlaybackDecision(reason: .displayAsleep, effectiveRate: 0, effectiveShaderFPS: 0)
        }
        if policy.pauseOnScreenLockOrSleep && snapshot.isScreenLocked {
            return DisplayPlaybackDecision(reason: .screenLocked, effectiveRate: 0, effectiveShaderFPS: 0)
        }
        if policy.pauseInLowPowerMode && snapshot.isLowPowerMode {
            return DisplayPlaybackDecision(reason: .lowPowerMode, effectiveRate: 0, effectiveShaderFPS: 0)
        }
        if policy.pauseOnThermalPressure &&
            (snapshot.thermalState == .serious || snapshot.thermalState == .critical) {
            return DisplayPlaybackDecision(reason: .thermalPressure, effectiveRate: 0, effectiveShaderFPS: 0)
        }
        if snapshot.isOnBattery {
            switch policy.batteryBehavior {
            case .pauseAlways:
                return DisplayPlaybackDecision(reason: .onBattery, effectiveRate: 0, effectiveShaderFPS: 0)
            case .pauseBelowThreshold:
                if snapshot.batteryPercent <= policy.batteryPauseThresholdPercent {
                    return DisplayPlaybackDecision(reason: .batteryBelowThreshold, effectiveRate: 0, effectiveShaderFPS: 0)
                }
            case .throttleOnBattery, .keepRunning:
                break
            }
        }
        if policy.pauseWhenOccluded {
            let isOccluded = policy.pauseOnlyOccludedDisplay
                ? snapshot.occludedDisplayIDs.contains(displayID)
                : snapshot.anyDisplayOccluded
            if isOccluded {
                return DisplayPlaybackDecision(reason: .occludedByWindow, effectiveRate: 0, effectiveShaderFPS: 0)
            }
        }

        let throttled = snapshot.isOnBattery && policy.batteryBehavior == .throttleOnBattery
        let rate = throttled ? min(policy.videoPlaybackRate, 0.75) : policy.videoPlaybackRate
        let fps = throttled ? min(baseShaderFPS, 15) : baseShaderFPS
        return DisplayPlaybackDecision(reason: .playing, effectiveRate: rate, effectiveShaderFPS: fps)
    }
}

struct ConnectedDisplayInfo: Identifiable, Sendable, Hashable {
    let id: String
    let name: String
    let resolutionText: String
    let isMain: Bool
}
