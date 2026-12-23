import AppKit
import CoreAudio
import Foundation
import Observation

nonisolated func audioHALVolumeListenerProc(
    _ inObjectID: AudioObjectID,
    _ inNumberAddresses: UInt32,
    _ inAddresses: UnsafePointer<AudioObjectPropertyAddress>,
    _ inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            AudioVolumeManager.shared.handleVolumeChangedFromHAL()
        }
    }
    return noErr
}

@Observable
@MainActor
final class AudioVolumeManager {
    static let shared = AudioVolumeManager()

    private(set) var currentVolume: Float = 0.5
    private(set) var isMuted: Bool = false

    /// Automatically save and restore master volume & mute per output device UID.
    var rememberVolumePerDevice: Bool = true {
        didSet {
            if !AppInfo.isRunningTests {
                UserDefaults.standard.set(rememberVolumePerDevice, forKey: Self.rememberVolumePerDeviceKey)
            }
        }
    }

    private(set) var savedDeviceVolumes: [String: Float] = [:]
    private(set) var savedDeviceMutes: [String: Bool] = [:]

    @ObservationIgnored private(set) var isMonitoring = false
    @ObservationIgnored private var monitoringClients: Set<String> = []
    @ObservationIgnored private var isSettingVolume = false
    @ObservationIgnored private var lastLocalVolumeWriteAt: Date = .distantPast
    @ObservationIgnored private var currentDeviceID = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var currentDeviceUID: String?
    @ObservationIgnored private var savedNonZeroVolume: Float = 0.5
    @ObservationIgnored private var pendingPersistTask: Task<Void, Never>?

    private static let virtualMainVolumeSelector: AudioObjectPropertySelector = 0x766D7663 // 'vmvc'
    private static let rememberVolumePerDeviceKey = "MonoHub_RememberVolumePerDevice"
    private static let savedDeviceVolumesKey = "MonoHub_SavedOutputDeviceVolumes"
    private static let savedDeviceMutesKey = "MonoHub_SavedOutputDeviceMutes"

    private init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.rememberVolumePerDeviceKey) != nil {
            self.rememberVolumePerDevice = defaults.bool(forKey: Self.rememberVolumePerDeviceKey)
        } else {
            self.rememberVolumePerDevice = true
        }
        if let dict = defaults.dictionary(forKey: Self.savedDeviceVolumesKey) as? [String: Double] {
            self.savedDeviceVolumes = dict.mapValues { Self.clamped(Float($0)) }
        }
        if let dict = defaults.dictionary(forKey: Self.savedDeviceMutesKey) as? [String: Bool] {
            self.savedDeviceMutes = dict
        }
    }

    func rememberedVolume(for uid: String) -> Float? {
        savedDeviceVolumes[uid]
    }

    func clearRememberedVolume(for uid: String) {
        savedDeviceVolumes.removeValue(forKey: uid)
        savedDeviceMutes.removeValue(forKey: uid)
        persistDeviceVolumesNow()
    }

    func clearAllRememberedVolumes() {
        savedDeviceVolumes.removeAll()
        savedDeviceMutes.removeAll()
        persistDeviceVolumesNow()
    }

    nonisolated static func clamped(_ value: Float) -> Float {
        value.clamped(to: 0...1)
    }

    func startMonitoring() {
        startMonitoring(client: "systemHUD")
    }

    func stopMonitoring() {
        stopMonitoring(client: "systemHUD")
    }

    func startMonitoring(client: String) {
        monitoringClients.insert(client)
        guard !isMonitoring else {
            readVolume(showHUDOnChange: false)
            return
        }
        guard !AppInfo.isRunningTests else {
            isMonitoring = true
            return
        }
        var defaultDevAddr = Self.defaultDeviceAddress
        AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject), &defaultDevAddr, audioHALVolumeListenerProc, nil)
        currentDeviceID = Self.defaultOutputDeviceID()
        attachDeviceListeners(to: currentDeviceID)
        isMonitoring = true
        readVolume(showHUDOnChange: false)
    }

    func stopMonitoring(client: String) {
        monitoringClients.remove(client)
        guard monitoringClients.isEmpty, isMonitoring else { return }
        guard !AppInfo.isRunningTests else {
            isMonitoring = false
            return
        }
        var defaultDevAddr = Self.defaultDeviceAddress
        _ = AudioObjectRemovePropertyListener(AudioObjectID(kAudioObjectSystemObject), &defaultDevAddr, audioHALVolumeListenerProc, nil)
        detachDeviceListeners(from: currentDeviceID)
        currentDeviceID = AudioObjectID(kAudioObjectUnknown)
        isMonitoring = false
    }

    func setVolume(_ volume: Float, showHUD: Bool = false) {
        guard !isSettingVolume else { return }
        isSettingVolume = true
        lastLocalVolumeWriteAt = Date()
        defer { isSettingVolume = false }

        let clamped = Self.clamped(volume)
        if clamped > 0.01 {
            savedNonZeroVolume = clamped
        }
        if currentVolume != clamped {
            currentVolume = clamped
        }

        if let uid = activeOutputUID() {
            recordVolume(clamped, muted: clamped <= 0.001 ? isMuted : false, for: uid)
        }

        guard !AppInfo.isRunningTests else {
            if isMuted && clamped > 0 {
                isMuted = false
            }
            return
        }

        let devID = Self.defaultOutputDeviceID()
        guard devID != kAudioObjectUnknown else { return }

        setHardwareVolume(clamped, on: devID)

        if isMuted && clamped > 0 {
            applyHardwareMute(false, on: devID)
        }

        if showHUD {
            let ctx = currentOutputDeviceContext()
            HUDManager.shared.showHUD(
                type: .volume,
                value: clamped,
                isMuted: isMuted,
                displayTitle: ctx.title,
                customIconName: ctx.iconName
            )
        }
    }

    func increaseVolume(step: Float = 0.0625) {
        syncIfNeeded()
        setVolume(currentVolume + step, showHUD: true)
    }

    func decreaseVolume(step: Float = 0.0625) {
        syncIfNeeded()
        setVolume(currentVolume - step, showHUD: true)
    }

    func toggleMute() {
        guard !isSettingVolume else { return }
        syncIfNeeded()
        isSettingVolume = true
        defer { isSettingVolume = false }

        let devID = Self.defaultOutputDeviceID()
        guard devID != kAudioObjectUnknown else { return }
        applyHardwareMute(!isMuted, on: devID)
        if let uid = activeOutputUID() {
            recordVolume(currentVolume, muted: isMuted, for: uid)
        }
        let ctx = currentOutputDeviceContext()
        HUDManager.shared.showHUD(
            type: .volume,
            value: currentVolume,
            isMuted: isMuted,
            displayTitle: ctx.title,
            customIconName: ctx.iconName
        )
    }

    func fetchVolume() {
        readVolume(showHUDOnChange: false)
    }

    func handleOutputDeviceChanged(to newDeviceID: AudioObjectID, uid newUID: String? = nil) {
        let resolvedUID = newUID ?? AudioDeviceManager.shared.availableOutputDevices.first(where: { $0.id == newDeviceID })?.uid

        // Save outgoing device's last volume before switching
        if let prevUID = currentDeviceUID, !prevUID.isEmpty, prevUID != resolvedUID {
            recordVolume(currentVolume, muted: isMuted, for: prevUID)
        }

        currentDeviceUID = resolvedUID

        if !AppInfo.isRunningTests {
            guard newDeviceID != kAudioObjectUnknown else { return }
            if isMonitoring && newDeviceID != currentDeviceID {
                detachDeviceListeners(from: currentDeviceID)
                currentDeviceID = newDeviceID
                attachDeviceListeners(to: newDeviceID)
            }
        } else {
            currentDeviceID = newDeviceID
        }

        // Restore remembered volume & mute for the newly active output device
        if rememberVolumePerDevice, let uid = resolvedUID, let remembered = savedDeviceVolumes[uid] {
            let rememberedMuted = savedDeviceMutes[uid] ?? false
            isSettingVolume = true
            lastLocalVolumeWriteAt = Date()
            currentVolume = remembered
            if remembered > 0.01 {
                savedNonZeroVolume = remembered
            }
            if !AppInfo.isRunningTests {
                setHardwareVolume(remembered, on: newDeviceID)
                if rememberedMuted != isMuted {
                    applyHardwareMute(rememberedMuted, on: newDeviceID)
                }
            } else {
                isMuted = rememberedMuted
            }
            isSettingVolume = false
            return
        }

        if !AppInfo.isRunningTests {
            readVolume(showHUDOnChange: false)
            if let uid = resolvedUID, !uid.isEmpty {
                recordVolume(currentVolume, muted: isMuted, for: uid)
            }
        }
    }

    private func activeOutputUID() -> String? {
        if let uid = AudioDeviceManager.shared.currentOutputDevice?.uid, !uid.isEmpty {
            return uid
        }
        return currentDeviceUID
    }

    private func recordVolume(_ volume: Float, muted: Bool, for uid: String) {
        guard rememberVolumePerDevice, !uid.isEmpty else { return }
        let clamped = Self.clamped(volume)
        let volChanged = abs((savedDeviceVolumes[uid] ?? -1) - clamped) >= 0.005
        let muteChanged = savedDeviceMutes[uid] != muted
        guard volChanged || muteChanged else { return }
        savedDeviceVolumes[uid] = clamped
        savedDeviceMutes[uid] = muted
        schedulePersistDeviceVolumes()
    }

    private func schedulePersistDeviceVolumes() {
        guard !AppInfo.isRunningTests else { return }
        pendingPersistTask?.cancel()
        pendingPersistTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.pendingPersistTask = nil
            self.persistDeviceVolumesNow()
        }
    }

    private func persistDeviceVolumesNow() {
        guard !AppInfo.isRunningTests else { return }
        let defaults = UserDefaults.standard
        defaults.set(savedDeviceVolumes.mapValues { Double($0) }, forKey: Self.savedDeviceVolumesKey)
        defaults.set(savedDeviceMutes, forKey: Self.savedDeviceMutesKey)
    }

#if DEBUG
    func resetRememberedVolumesForTests() {
        savedDeviceVolumes.removeAll()
        savedDeviceMutes.removeAll()
        currentDeviceUID = nil
        currentDeviceID = AudioObjectID(kAudioObjectUnknown)
        currentVolume = 0.5
        isMuted = false
        rememberVolumePerDevice = true
    }
#endif

    func handleVolumeChangedFromHAL() {
        guard isMonitoring, !isSettingVolume else { return }
        let newDeviceID = Self.defaultOutputDeviceID()
        if newDeviceID != currentDeviceID {
            detachDeviceListeners(from: currentDeviceID)
            currentDeviceID = newDeviceID
            attachDeviceListeners(to: newDeviceID)
        }
        if Date().timeIntervalSince(lastLocalVolumeWriteAt) < 0.20 {
            return
        }
        readVolume(showHUDOnChange: false)
    }

    private func syncIfNeeded() {
        if !isMonitoring {
            readVolume(showHUDOnChange: false)
        }
    }

    private func setHardwareVolume(_ volume: Float, on devID: AudioObjectID) {
        var vol = Float32(volume)
        let size = UInt32(MemoryLayout<Float32>.size)

        var virtualAddr = Self.virtualMainVolumeAddress
        if Self.isPropertySettable(devID: devID, address: &virtualAddr),
           AudioObjectSetPropertyData(devID, &virtualAddr, 0, nil, size, &vol) == noErr {
            return
        }

        var masterAddr = Self.volumeAddress(element: kAudioObjectPropertyElementMain)
        if Self.isPropertySettable(devID: devID, address: &masterAddr),
           AudioObjectSetPropertyData(devID, &masterAddr, 0, nil, size, &vol) == noErr {
            return
        }

        for channel: UInt32 in [1, 2] {
            var chAddr = Self.volumeAddress(element: channel)
            if Self.isPropertySettable(devID: devID, address: &chAddr) {
                AudioObjectSetPropertyData(devID, &chAddr, 0, nil, size, &vol)
            }
        }
    }

    private func applyHardwareMute(_ muted: Bool, on devID: AudioObjectID) {
        lastLocalVolumeWriteAt = Date()
        if muted && currentVolume > 0.01 {
            savedNonZeroVolume = currentVolume
        }

        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var handled = false

        var masterMute = Self.muteAddress(element: kAudioObjectPropertyElementMain)
        if Self.isPropertySettable(devID: devID, address: &masterMute),
           AudioObjectSetPropertyData(devID, &masterMute, 0, nil, size, &value) == noErr {
            handled = true
        }

        if !handled {
            for channel: UInt32 in [1, 2] {
                var chMute = Self.muteAddress(element: channel)
                if Self.isPropertySettable(devID: devID, address: &chMute),
                   AudioObjectSetPropertyData(devID, &chMute, 0, nil, size, &value) == noErr {
                    handled = true
                }
            }
        }

        if !handled {
            if muted {
                setHardwareVolume(0.0, on: devID)
            } else {
                let restore = savedNonZeroVolume > 0.01 ? savedNonZeroVolume : 0.5
                setHardwareVolume(restore, on: devID)
                if currentVolume != restore {
                    currentVolume = restore
                }
            }
        } else if !muted && currentVolume <= 0.01 {
            let restore = savedNonZeroVolume > 0.01 ? savedNonZeroVolume : 0.5
            setHardwareVolume(restore, on: devID)
            currentVolume = restore
        }

        if isMuted != muted {
            isMuted = muted
        }
    }

    private func readVolume(showHUDOnChange: Bool) {
        let devID = Self.defaultOutputDeviceID()
        guard devID != kAudioObjectUnknown else { return }

        var vol: Float32 = currentVolume
        var size = UInt32(MemoryLayout<Float32>.size)
        var found = false

        for var addr in [
            Self.virtualMainVolumeAddress,
            Self.volumeAddress(element: kAudioObjectPropertyElementMain),
            Self.volumeAddress(element: 1),
            Self.volumeAddress(element: 2)
        ] {
            if AudioObjectHasProperty(devID, &addr),
               AudioObjectGetPropertyData(devID, &addr, 0, nil, &size, &vol) == noErr {
                found = true
                break
            }
        }

        var mutedVal: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        for var muteAddr in [
            Self.muteAddress(element: kAudioObjectPropertyElementMain),
            Self.muteAddress(element: 1),
            Self.muteAddress(element: 2)
        ] {
            if AudioObjectHasProperty(devID, &muteAddr),
               AudioObjectGetPropertyData(devID, &muteAddr, 0, nil, &muteSize, &mutedVal) == noErr {
                break
            }
        }

        let newMuted = mutedVal == 1
        let newVolume = found ? Self.clamped(vol) : currentVolume
        if newVolume > 0.01 {
            savedNonZeroVolume = newVolume
        }
        let volumeChanged = abs(currentVolume - newVolume) >= 0.005
        let muteChanged = isMuted != newMuted
        if volumeChanged {
            currentVolume = newVolume
        }
        if muteChanged {
            isMuted = newMuted
        }
        if (volumeChanged || muteChanged), let uid = activeOutputUID() {
            recordVolume(newVolume, muted: newMuted, for: uid)
        }
        if showHUDOnChange && (volumeChanged || muteChanged) {
            let ctx = currentOutputDeviceContext()
            HUDManager.shared.showHUD(
                type: .volume,
                value: newVolume,
                isMuted: newMuted,
                displayTitle: ctx.title,
                customIconName: ctx.iconName
            )
        }
    }

    private func currentOutputDeviceContext() -> (title: String?, iconName: String?) {
        if AudioDeviceManager.shared.currentOutputDevice == nil {
            AudioDeviceManager.shared.refreshDevices()
        }
        guard let dev = AudioDeviceManager.shared.currentOutputDevice else {
            return (nil, nil)
        }
        return (dev.name, dev.iconName)
    }

    private func attachDeviceListeners(to deviceID: AudioObjectID) {
        guard deviceID != kAudioObjectUnknown else { return }
        for var addr in Self.listenedOutputAddresses {
            if AudioObjectHasProperty(deviceID, &addr) {
                AudioObjectAddPropertyListener(deviceID, &addr, audioHALVolumeListenerProc, nil)
            }
        }
    }

    private func detachDeviceListeners(from deviceID: AudioObjectID) {
        guard deviceID != kAudioObjectUnknown else { return }
        for var addr in Self.listenedOutputAddresses {
            _ = AudioObjectRemovePropertyListener(deviceID, &addr, audioHALVolumeListenerProc, nil)
        }
    }

    private static var listenedOutputAddresses: [AudioObjectPropertyAddress] {
        [
            virtualMainVolumeAddress,
            volumeAddress(element: kAudioObjectPropertyElementMain),
            volumeAddress(element: 1),
            muteAddress(element: kAudioObjectPropertyElementMain),
            muteAddress(element: 1)
        ]
    }

    private static func isPropertySettable(devID: AudioObjectID, address: inout AudioObjectPropertyAddress) -> Bool {
        guard AudioObjectHasProperty(devID, &address) else { return false }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(devID, &address, &settable) == noErr else { return false }
        return settable.boolValue
    }

    private static var defaultDeviceAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static var virtualMainVolumeAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: virtualMainVolumeSelector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func muteAddress(element: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
    }

    private static func volumeAddress(element: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
    }

    private static func defaultOutputDeviceID() -> AudioObjectID {
        var deviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = defaultDeviceAddress
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID)
        return status == noErr ? deviceID : kAudioObjectUnknown
    }
}
