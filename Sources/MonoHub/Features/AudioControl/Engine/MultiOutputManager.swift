import AppKit
import CoreAudio
import Foundation
import Observation

struct MultiOutputSubDevice: Identifiable, Equatable, Sendable {
    var id: String { device.uid }
    let device: AudioDeviceInfo
    var volume: Float
    var isMuted: Bool
}

/// Manages a 1-click temporary CoreAudio Multi-Output (Audio Sharing) Aggregate Device
/// with independent per-subdevice hardware volume and mute control.
/// Automatically destroys the temporary aggregate device on stop, deactivation, or app quit.
@Observable
@MainActor
final class MultiOutputManager {
    static let shared = MultiOutputManager()

    private(set) var isActive: Bool = false
    private(set) var aggregateDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private(set) var aggregateDeviceUID: String?
    private(set) var activeSubDevices: [MultiOutputSubDevice] = []
    private(set) var lastError: String?

    /// Device UIDs selected by the user to include when starting Multi-Output.
    var selectedDeviceUIDs: Set<String> = []

    @ObservationIgnored private var previousOutputDeviceUID: String?
    @ObservationIgnored private var terminationObserver: (any NSObjectProtocol)?

    private static let virtualMainVolumeSelector: AudioObjectPropertySelector = 0x766D7663 // 'vmvc'
    private static let multiOutputUIDPrefix = "com.monohub.multioutput."

    private init() {
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                MultiOutputManager.shared.stopMultiOutput(restorePreviousOutput: false)
            }
        }
    }

    /// Physical / non-MonoHub-temporary output devices eligible for Multi-Output sharing.
    var eligibleOutputDevices: [AudioDeviceInfo] {
        AudioDeviceManager.shared.availableOutputDevices.filter {
            !$0.uid.hasPrefix(Self.multiOutputUIDPrefix)
        }
    }

    var canStart: Bool {
        let validSelected = eligibleOutputDevices.filter { selectedDeviceUIDs.contains($0.uid) }
        return validSelected.count >= 2
    }

    func toggleDeviceSelection(_ uid: String) {
        if selectedDeviceUIDs.contains(uid) {
            selectedDeviceUIDs.remove(uid)
        } else {
            selectedDeviceUIDs.insert(uid)
        }
    }

    @discardableResult
    func startMultiOutput(deviceUIDs: [String]? = nil) -> Bool {
        lastError = nil

        let requestedUIDs: [String]
        if let deviceUIDs {
            requestedUIDs = deviceUIDs
        } else {
            requestedUIDs = eligibleOutputDevices
                .filter { selectedDeviceUIDs.contains($0.uid) }
                .map(\.uid)
        }

        let matchedDevices = requestedUIDs.compactMap { uid in
            eligibleOutputDevices.first(where: { $0.uid == uid })
        }

        guard matchedDevices.count >= 2 else {
            lastError = localized("Select at least 2 output devices to start Multi-Output.")
            return false
        }

        if isActive {
            stopMultiOutput(restorePreviousOutput: false)
        }

        previousOutputDeviceUID = AudioDeviceManager.shared.currentOutputDevice?.uid

        let aggUID = "\(Self.multiOutputUIDPrefix)\(UUID().uuidString)"
        let clockMasterUID = matchedDevices[0].uid

        if AppInfo.isRunningTests {
            aggregateDeviceID = AudioObjectID(99001)
            aggregateDeviceUID = aggUID
            activeSubDevices = matchedDevices.map {
                MultiOutputSubDevice(device: $0, volume: 0.75, isMuted: false)
            }
            isActive = true
            return true
        }

        let subDeviceDicts: [[String: Any]] = matchedDevices.enumerated().map { index, dev in
            [
                kAudioSubDeviceUIDKey as String: dev.uid,
                kAudioSubDeviceDriftCompensationKey as String: index != 0
            ]
        }

        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "MonoHub Multi-Output",
            kAudioAggregateDeviceUIDKey as String: aggUID,
            kAudioAggregateDeviceMainSubDeviceKey as String: clockMasterUID,
            kAudioAggregateDeviceIsPrivateKey as String: false,
            kAudioAggregateDeviceIsStackedKey as String: true,
            kAudioAggregateDeviceSubDeviceListKey as String: subDeviceDicts
        ]

        var newAggID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &newAggID)
        guard status == noErr, newAggID != kAudioObjectUnknown else {
            lastError = localized("Could not create Multi-Output device.")
            return false
        }

        aggregateDeviceID = newAggID
        aggregateDeviceUID = aggUID
        activeSubDevices = matchedDevices.map { dev in
            let state = Self.readDeviceVolumeAndMute(deviceID: dev.id)
            return MultiOutputSubDevice(device: dev, volume: state.volume, isMuted: state.isMuted)
        }
        isActive = true

        // Switch system default output to the newly created Multi-Output device
        let aggInfo = AudioDeviceInfo(
            id: newAggID,
            uid: aggUID,
            name: "MonoHub Multi-Output",
            isInput: false,
            isOutput: true,
            transportType: .virtual
        )
        AudioDeviceManager.shared.selectOutputDevice(aggInfo)
        return true
    }

    func stopMultiOutput(restorePreviousOutput: Bool = true) {
        let prevUID = previousOutputDeviceUID
        previousOutputDeviceUID = nil

        if restorePreviousOutput,
           let prevUID,
           !prevUID.hasPrefix(Self.multiOutputUIDPrefix),
           let prevDevice = AudioDeviceManager.shared.availableOutputDevices.first(where: { $0.uid == prevUID }) {
            AudioDeviceManager.shared.selectOutputDevice(prevDevice)
        }

        if aggregateDeviceID != kAudioObjectUnknown {
            if !AppInfo.isRunningTests {
                AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            }
            aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
        }
        aggregateDeviceUID = nil
        activeSubDevices = []
        isActive = false
        lastError = nil

        if !AppInfo.isRunningTests {
            AudioDeviceManager.shared.refreshDevices()
        }
    }

    func setSubDeviceVolume(_ volume: Float, for uid: String) {
        let clamped = max(0.0, min(1.0, volume))
        guard let idx = activeSubDevices.firstIndex(where: { $0.id == uid }) else { return }
        activeSubDevices[idx].volume = clamped
        if clamped > 0.01 && activeSubDevices[idx].isMuted {
            activeSubDevices[idx].isMuted = false
            if !AppInfo.isRunningTests {
                Self.writeHardwareMute(false, on: activeSubDevices[idx].device.id)
            }
        }
        if !AppInfo.isRunningTests {
            Self.writeHardwareVolume(clamped, on: activeSubDevices[idx].device.id)
        }
    }

    func toggleSubDeviceMute(for uid: String) {
        guard let idx = activeSubDevices.firstIndex(where: { $0.id == uid }) else { return }
        let newMuted = !activeSubDevices[idx].isMuted
        activeSubDevices[idx].isMuted = newMuted
        if !AppInfo.isRunningTests {
            Self.writeHardwareMute(newMuted, on: activeSubDevices[idx].device.id)
        }
    }

    func refreshSubDeviceLevels() {
        guard isActive, !AppInfo.isRunningTests else { return }
        for idx in activeSubDevices.indices {
            let state = Self.readDeviceVolumeAndMute(deviceID: activeSubDevices[idx].device.id)
            activeSubDevices[idx].volume = state.volume
            activeSubDevices[idx].isMuted = state.isMuted
        }
    }

    private static func readDeviceVolumeAndMute(deviceID: AudioObjectID) -> (volume: Float, isMuted: Bool) {
        var vol: Float32 = 0.75
        var size = UInt32(MemoryLayout<Float32>.size)
        let volAddrs: [AudioObjectPropertyAddress] = [
            AudioObjectPropertyAddress(mSelector: virtualMainVolumeSelector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: 1)
        ]
        for var addr in volAddrs {
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr {
                break
            }
        }

        var mutedVal: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        let muteAddrs: [AudioObjectPropertyAddress] = [
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: 1)
        ]
        for var addr in muteAddrs {
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &muteSize, &mutedVal) == noErr {
                break
            }
        }
        return (max(0.0, min(1.0, vol)), mutedVal == 1)
    }

    private static func writeHardwareVolume(_ volume: Float, on devID: AudioObjectID) {
        var vol = Float32(max(0.0, min(1.0, volume)))
        let size = UInt32(MemoryLayout<Float32>.size)
        var virtualAddr = AudioObjectPropertyAddress(
            mSelector: virtualMainVolumeSelector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if isSettable(devID, &virtualAddr),
           AudioObjectSetPropertyData(devID, &virtualAddr, 0, nil, size, &vol) == noErr {
            return
        }
        var mainAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if isSettable(devID, &mainAddr),
           AudioObjectSetPropertyData(devID, &mainAddr, 0, nil, size, &vol) == noErr {
            return
        }
        for ch: UInt32 in [1, 2] {
            var chAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: ch
            )
            if isSettable(devID, &chAddr) {
                AudioObjectSetPropertyData(devID, &chAddr, 0, nil, size, &vol)
            }
        }
    }

    private static func writeHardwareMute(_ muted: Bool, on devID: AudioObjectID) {
        var val: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var mainAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if isSettable(devID, &mainAddr),
           AudioObjectSetPropertyData(devID, &mainAddr, 0, nil, size, &val) == noErr {
            return
        }
        for ch: UInt32 in [1, 2] {
            var chAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: ch
            )
            if isSettable(devID, &chAddr) {
                AudioObjectSetPropertyData(devID, &chAddr, 0, nil, size, &val)
            }
        }
    }

    private static func isSettable(_ devID: AudioObjectID, _ addr: inout AudioObjectPropertyAddress) -> Bool {
        guard AudioObjectHasProperty(devID, &addr) else { return false }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(devID, &addr, &settable) == noErr else { return false }
        return settable.boolValue
    }

#if DEBUG
    func resetForTests() {
        stopMultiOutput(restorePreviousOutput: false)
        selectedDeviceUIDs.removeAll()
        lastError = nil
    }
#endif
}
