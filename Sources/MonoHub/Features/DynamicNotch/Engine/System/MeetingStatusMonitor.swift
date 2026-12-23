import AppKit
import CoreAudio
import CoreMediaIO
import Foundation
import Observation

nonisolated struct MeetingAppDescriptor: Equatable, Sendable {
    let bundleID: String
    let displayName: String
    let isBrowser: Bool
}

@Observable
@MainActor
final class MeetingStatusMonitor {
    static let shared = MeetingStatusMonitor()

    private(set) var isMicActive: Bool = false
    private(set) var isCameraActive: Bool = false
    private(set) var activeAppName: String? = nil
    private(set) var isRunning: Bool = false

    @ObservationIgnored private let queue = DispatchQueue(label: "com.antigravity.monohub.meetingstatus", qos: .utility)
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var currentPollInterval: TimeInterval = 0
    @ObservationIgnored private var powerStateObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var isProbing = false
    @ObservationIgnored private var isPaused = false

    nonisolated static let knownMeetingApps: [MeetingAppDescriptor] = [
        MeetingAppDescriptor(bundleID: "us.zoom.xos", displayName: "Zoom", isBrowser: false),
        MeetingAppDescriptor(bundleID: "com.microsoft.teams2", displayName: "Teams", isBrowser: false),
        MeetingAppDescriptor(bundleID: "com.microsoft.teams", displayName: "Teams", isBrowser: false),
        MeetingAppDescriptor(bundleID: "com.apple.FaceTime", displayName: "FaceTime", isBrowser: false),
        MeetingAppDescriptor(bundleID: "Cisco-Systems.Spark", displayName: "Webex", isBrowser: false),
        MeetingAppDescriptor(bundleID: "com.cisco.webexmeetingsapp", displayName: "Webex", isBrowser: false),
        MeetingAppDescriptor(bundleID: "com.tinyspeck.slackmacgap", displayName: "Slack", isBrowser: false),
        MeetingAppDescriptor(bundleID: "com.hnc.Discord", displayName: "Discord", isBrowser: false),
        MeetingAppDescriptor(bundleID: "com.google.Chrome", displayName: "Meet", isBrowser: true),
        MeetingAppDescriptor(bundleID: "com.apple.Safari", displayName: "Meet", isBrowser: true),
        MeetingAppDescriptor(bundleID: "company.thebrowser.Browser", displayName: "Meet", isBrowser: true),
        MeetingAppDescriptor(bundleID: "com.brave.Browser", displayName: "Meet", isBrowser: true),
        MeetingAppDescriptor(bundleID: "com.microsoft.edgemac", displayName: "Meet", isBrowser: true),
        MeetingAppDescriptor(bundleID: "org.mozilla.firefox", displayName: "Meet", isBrowser: true)
    ]

    nonisolated private static let knownMeetingAppsByBundleID: [String: MeetingAppDescriptor] = Dictionary(
        uniqueKeysWithValues: knownMeetingApps.map { ($0.bundleID, $0) }
    )

    nonisolated static func recommendedPollInterval(isInCall: Bool, isLowPowerMode: Bool) -> TimeInterval {
        if isLowPowerMode {
            return isInCall ? 5.0 : 10.0
        }
        return isInCall ? 2.5 : 5.0
    }

    var isInCall: Bool {
        (isMicActive || isCameraActive) && activeAppName != nil
    }

    var shouldShowMeetingPill: Bool {
        isInCall
    }

    private init() {}

    func start() {
        guard !isRunning, !AppInfo.isRunningTests else { return }
        isRunning = true
        isPaused = NotchWindowController.shared.isDisplayAsleep || AppExclusionManager.shared.isSuppressed
        registerPowerObserver()
        if !isPaused {
            schedulePolling(immediateRefresh: true)
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        isProbing = false
        unregisterPowerObserver()
        stopPolling()
        resetState()
    }

    func setPaused(_ paused: Bool) {
        guard isRunning, isPaused != paused else { return }
        isPaused = paused
        if paused {
            stopPolling()
        } else {
            schedulePolling(immediateRefresh: true)
        }
    }

    private func registerPowerObserver() {
        unregisterPowerObserver()
        powerStateObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning, !self.isPaused else { return }
                self.schedulePolling(immediateRefresh: false)
            }
        }
    }

    private func unregisterPowerObserver() {
        if let powerStateObserver {
            NotificationCenter.default.removeObserver(powerStateObserver)
            self.powerStateObserver = nil
        }
    }

    private func resetState() {
        if isMicActive { isMicActive = false }
        if isCameraActive { isCameraActive = false }
        if activeAppName != nil { activeAppName = nil }
    }

    private func schedulePolling(immediateRefresh: Bool) {
        let interval = Self.recommendedPollInterval(
            isInCall: isInCall,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
        if let timer = pollTimer, timer.isValid, abs(currentPollInterval - interval) < 0.05 {
            if immediateRefresh { refreshNow() }
            return
        }
        stopPolling()
        currentPollInterval = interval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshNow()
            }
        }
        timer.tolerance = interval * 0.25
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        if immediateRefresh {
            refreshNow()
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
        currentPollInterval = 0
    }

    private func refreshNow() {
        guard isRunning, !isPaused, !isProbing else { return }
        let runningIDs = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        let frontmostID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let matchedApp = Self.resolveMeetingAppName(runningBundleIDs: runningIDs, frontmostBundleID: frontmostID)

        // If no meeting app or browser is running at all, skip CoreAudio/CoreMediaIO probing
        guard matchedApp != nil else {
            let wasInCall = isInCall
            resetState()
            if wasInCall {
                schedulePolling(immediateRefresh: false)
            }
            return
        }

        isProbing = true
        queue.async { [weak self] in
            let micActive = Self.isAnyMicrophoneRunning()
            let camActive = Self.isAnyCameraRunning()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isProbing = false
                guard self.isRunning, !self.isPaused else { return }
                let wasInCall = self.isInCall
                if self.isMicActive != micActive { self.isMicActive = micActive }
                if self.isCameraActive != camActive { self.isCameraActive = camActive }
                let resolvedName = (micActive || camActive) ? matchedApp : nil
                if self.activeAppName != resolvedName { self.activeAppName = resolvedName }
                if wasInCall != self.isInCall {
                    self.schedulePolling(immediateRefresh: false)
                }
            }
        }
    }

    nonisolated static func resolveMeetingAppName(
        runningBundleIDs: [String],
        frontmostBundleID: String? = nil
    ) -> String? {
        // Prefer frontmost app if it is a known meeting app or browser
        if let frontmost = frontmostBundleID,
           let match = knownMeetingAppsByBundleID[frontmost] {
            return match.displayName
        }
        let runningSet = Set(runningBundleIDs)
        // Prefer dedicated conferencing apps over browsers
        for app in knownMeetingApps where !app.isBrowser {
            if runningSet.contains(app.bundleID) {
                return app.displayName
            }
        }
        for app in knownMeetingApps where app.isBrowser {
            if runningSet.contains(app.bundleID) {
                return app.displayName
            }
        }
        return nil
    }

    // MARK: - CoreAudio Microphone Hardware Probe

    nonisolated private static func isAnyMicrophoneRunning() -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return false
        }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.stride
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &deviceIDs) == noErr else {
            return false
        }

        for deviceID in deviceIDs {
            // Check if device has input streams
            var inputStreamsAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(deviceID, &inputStreamsAddr, 0, nil, &streamSize) == noErr,
                  streamSize > 0 else {
                continue
            }

            var runningAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            var isRunning: UInt32 = 0
            var propSize = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(deviceID, &runningAddr, 0, nil, &propSize, &isRunning) == noErr, isRunning != 0 {
                return true
            }
        }
        return false
    }

    // MARK: - CoreMediaIO Camera Hardware Probe

    nonisolated private static func isAnyCameraRunning() -> Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return false
        }

        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.stride
        var devices = [CMIODeviceID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, dataSize, &used, &devices) == noErr else {
            return false
        }

        for device in devices {
            var runningAddr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            var isRunning: UInt32 = 0
            var propUsed: UInt32 = 0
            let propSize = UInt32(MemoryLayout<UInt32>.size)
            if CMIOObjectGetPropertyData(device, &runningAddr, 0, nil, propSize, &propUsed, &isRunning) == noErr, isRunning != 0 {
                return true
            }
        }
        return false
    }
}
