import Testing
import AppKit
import Foundation
import CoreAudio
@testable import MonoHub

@Suite("Audio Device Manager & Route Selector Tests", .serialized)
@MainActor
struct AudioDeviceManagerTests {

    @Test("Audio transport type raw values map correctly")
    func transportTypeMapping() {
        #expect(AudioTransportType(rawValue: kAudioDeviceTransportTypeBuiltIn) == .builtIn)
        #expect(AudioTransportType(rawValue: kAudioDeviceTransportTypeBluetooth) == .bluetooth)
        #expect(AudioTransportType(rawValue: kAudioDeviceTransportTypeBluetoothLE) == .bluetooth)
        #expect(AudioTransportType(rawValue: kAudioDeviceTransportTypeHDMI) == .hdmi)
        #expect(AudioTransportType(rawValue: kAudioDeviceTransportTypeDisplayPort) == .displayPort)
        #expect(AudioTransportType(rawValue: kAudioDeviceTransportTypeUSB) == .usb)
        #expect(AudioTransportType(rawValue: kAudioDeviceTransportTypeAirPlay) == .airPlay)
        #expect(AudioTransportType(rawValue: kAudioDeviceTransportTypeVirtual) == .virtual)
        #expect(AudioTransportType(rawValue: kAudioDeviceTransportTypeContinuityCaptureWired) == .continuity)
        #expect(AudioTransportType(rawValue: kAudioDeviceTransportTypeContinuityCaptureWireless) == .continuity)
        #expect(AudioTransportType(rawValue: 99999) == .other(99999))
    }

    @Test("Audio device info provides accurate SF Symbols based on name and transport")
    func audioDeviceIcons() {
        let airPodsMax = AudioDeviceInfo(
            id: 1,
            uid: "ap-max",
            name: "João's AirPods Max",
            isInput: false,
            isOutput: true,
            transportType: .bluetooth
        )
        #expect(airPodsMax.iconName == "airpodsmax")

        let airPodsPro = AudioDeviceInfo(
            id: 2,
            uid: "ap-pro",
            name: "AirPods Pro",
            isInput: true,
            isOutput: false,
            transportType: .bluetooth
        )
        #expect(airPodsPro.iconName == "airpodspro")

        let airPodsGen = AudioDeviceInfo(
            id: 3,
            uid: "ap-gen",
            name: "AirPods",
            isInput: false,
            isOutput: true,
            transportType: .bluetooth
        )
        #expect(airPodsGen.iconName == "airpods")

        let builtInSpeakers = AudioDeviceInfo(
            id: 4,
            uid: "builtin-spk",
            name: "MacBook Pro Speakers",
            isInput: false,
            isOutput: true,
            transportType: .builtIn
        )
        #expect(builtInSpeakers.iconName == "laptopcomputer")

        let builtInMic = AudioDeviceInfo(
            id: 5,
            uid: "builtin-mic",
            name: "MacBook Pro Microphone",
            isInput: true,
            isOutput: false,
            transportType: .builtIn
        )
        #expect(builtInMic.iconName == "mic.fill")

        let hdmiDisplay = AudioDeviceInfo(
            id: 6,
            uid: "hdmi-mon",
            name: "LG UltraFine 4K",
            isInput: false,
            isOutput: true,
            transportType: .hdmi
        )
        #expect(hdmiDisplay.iconName == "display")

        let continuityMic = AudioDeviceInfo(
            id: 7,
            uid: "iphone-mic",
            name: "iPhone Microphone",
            isInput: true,
            isOutput: false,
            transportType: .continuity
        )
        #expect(continuityMic.iconName == "iphone")
    }

    @Test("Audio device manager handles output and input device selection")
    func audioDeviceSelection() {
        let manager = AudioDeviceManager.shared

        let output = AudioDeviceInfo(
            id: 101,
            uid: "test-out",
            name: "Studio Headphones",
            isInput: false,
            isOutput: true,
            transportType: .builtIn
        )
        manager.selectOutputDevice(output)
        #expect(manager.currentOutputDevice?.id == 101)

        let input = AudioDeviceInfo(
            id: 202,
            uid: "test-in",
            name: "Podcast Microphone",
            isInput: true,
            isOutput: false,
            transportType: .usb
        )
        manager.selectInputDevice(input)
        #expect(manager.currentInputDevice?.id == 202)
    }

    @Test("Audio device manager toggles input mute and sets levels appropriately")
    func inputMuteToggling() {
        let manager = AudioDeviceManager.shared

        manager.setInputMuted(true)
        #expect(manager.isInputMuted)
        #expect(manager.micLevel == 0.0)

        manager.toggleInputMute()
        #expect(!manager.isInputMuted)

        manager.toggleInputMute()
        #expect(manager.isInputMuted)
    }

    @Test("HUDEvent correctly formats microphone mute and active states")
    func hudEventMicrophoneFormatting() {
        let mutedHUD = HUDEvent(type: .micMute, value: 0.0, isMuted: true)
        #expect(mutedHUD.percentageString == localized("Muted"))

        let activeHUD = HUDEvent(type: .micMute, value: 0.85, isMuted: false)
        #expect(activeHUD.percentageString == localized("Microphone Active"))
    }

    @Test("Preferences toggle audio route selector and adapt expanded height")
    func preferencesAndHeight() {
        let prefs = NotchPreferences.shared
        let original = prefs.musicShowAudioRouteSelector
        let originalAuto = prefs.autoAdjustHeight
        prefs.autoAdjustHeight = true

        prefs.musicShowAudioRouteSelector = true
        let heightWith = prefs.effectiveExpandedHeight(for: .music)

        prefs.musicShowAudioRouteSelector = false
        let heightWithout = prefs.effectiveExpandedHeight(for: .music)

        #expect(heightWith > heightWithout)
        #expect(heightWith - heightWithout == 53)

        let origMicMeter = prefs.musicEnableMicLevelMeter
        prefs.musicEnableMicLevelMeter = true
        #expect(prefs.musicEnableMicLevelMeter == true)
        prefs.musicEnableMicLevelMeter = false
        #expect(prefs.musicEnableMicLevelMeter == false)
        prefs.musicEnableMicLevelMeter = origMicMeter

        prefs.musicShowAudioRouteSelector = original
        prefs.autoAdjustHeight = originalAuto
    }

    @Test("Portuguese localizations exist for audio route and microphone controls")
    func portugueseLocalizations() {
        #expect(PortugueseStrings.table["Audio Output"] == "Saída de Áudio")
        #expect(PortugueseStrings.table["Select Audio Output Device"] == "Selecionar Saída de Áudio")
        #expect(PortugueseStrings.table["Microphone"] == "Microfone")
        #expect(PortugueseStrings.table["Microphone Muted"] == "Microfone Silenciado")
        #expect(PortugueseStrings.table["Mute Microphone"] == "Silenciar Microfone")
        #expect(PortugueseStrings.table["Unmute Microphone"] == "Ativar Microfone")
        #expect(PortugueseStrings.table["Voice Isolation"] == "Isolamento de Voz")
        #expect(PortugueseStrings.table["Voice Isolation & Microphone Modes"] == "Isolamento de Voz e Modos do Microfone")
        #expect(PortugueseStrings.table["Microphone Mode"] == "Modo do Microfone")
        #expect(PortugueseStrings.table["App Mixer"] == "Mixer de Apps")
        #expect(PortugueseStrings.table["Devices & Mic"] == "Dispositivos & Mic")
        #expect(PortugueseStrings.table["Speakers"] == "Alto-falantes")
        #expect(PortugueseStrings.table["Bluetooth & Audio"] == "Bluetooth & Áudio")
        #expect(PortugueseStrings.table["Audio Routing & Fixed Microphone"] == "Roteamento de Áudio & Microfone Fixo")
        #expect(PortugueseStrings.table["Fixed Default Microphone"] == "Microfone Padrão Fixo")
        #expect(PortugueseStrings.table["Microphone Locked"] == "Microfone Travado")
        #expect(PortugueseStrings.table["Lock Current Mic"] == "Travar Microfone Atual")
        #expect(PortugueseStrings.table["Sound & Headphone Output"] == "Saída de Som & Fone")
        #expect(PortugueseStrings.table["Sound & Audio Control"] == "Controle de Som & Áudio")
        #expect(PortugueseStrings.table["Per-Application Volume Mixer"] == "Mixer de Volume por Aplicativo")
    }

    @Test("Microphone locking, unlocking and toggling works as expected")
    func microphoneLockingAndToggling() {
        let manager = AudioDeviceManager.shared
        let usbMic = AudioDeviceInfo(
            id: 301,
            uid: "usb-maono-pm421",
            name: "Maono AU-PM421 USB Microphone",
            isInput: true,
            isOutput: false,
            transportType: .usb
        )
        let builtInMic = AudioDeviceInfo(
            id: 302,
            uid: "builtin-internal-mic",
            name: "MacBook Pro Microphone",
            isInput: true,
            isOutput: false,
            transportType: .builtIn
        )

        manager.setTestState(
            availableInputs: [usbMic, builtInMic],
            availableOutputs: [],
            currentInput: builtInMic
        )

        // Lock to USB Maono
        manager.lockMicrophone(to: usbMic)
        #expect(manager.isMicrophoneLocked)
        #expect(manager.lockedMicrophoneUID == "usb-maono-pm421")
        #expect(manager.lockedMicrophoneName == "Maono AU-PM421 USB Microphone")
        #expect(manager.currentInputDevice?.id == 301)
        #expect(manager.isCurrentMicrophoneLocked)

        // Toggle unlocks
        manager.toggleMicrophoneLock()
        #expect(!manager.isMicrophoneLocked)
        #expect(!manager.isCurrentMicrophoneLocked)

        // Toggle locks again to current device
        manager.toggleMicrophoneLock()
        #expect(manager.isMicrophoneLocked)
        #expect(manager.lockedMicrophoneUID == "usb-maono-pm421")

        // Unlock
        manager.unlockMicrophone()
        #expect(!manager.isMicrophoneLocked)
    }

    @Test("Enforcing microphone lock restores Maono USB mic when macOS/AirPods hijack input")
    func enforceMicrophoneLockWhenAirPodsConnect() {
        let manager = AudioDeviceManager.shared
        let maonoMic = AudioDeviceInfo(
            id: 401,
            uid: "maono-usb-mic-uid",
            name: "Maono USB Audio",
            isInput: true,
            isOutput: false,
            transportType: .usb
        )
        let airPodsMic = AudioDeviceInfo(
            id: 402,
            uid: "airpods-pro-mic-uid",
            name: "AirPods Pro",
            isInput: true,
            isOutput: false,
            transportType: .bluetooth
        )

        // Lock microphone to Maono
        manager.setTestState(
            availableInputs: [maonoMic, airPodsMic],
            availableOutputs: [],
            currentInput: maonoMic
        )
        manager.lockMicrophone(to: maonoMic)
        #expect(manager.currentInputDevice?.name == "Maono USB Audio")

        // Simulate macOS changing input to AirPods Pro when connected
        manager.setTestState(
            availableInputs: [maonoMic, airPodsMic],
            availableOutputs: [],
            currentInput: airPodsMic
        )
        #expect(manager.currentInputDevice?.name == "AirPods Pro")

        // Enforce lock should instantly restore Maono as input
        manager.enforceMicrophoneLockIfNeeded()
        #expect(manager.currentInputDevice?.name == "Maono USB Audio")
        #expect(manager.currentInputDevice?.id == 401)
        #expect(manager.isCurrentMicrophoneLocked)

        manager.unlockMicrophone()
    }

    @Test("Preferred output routing selects preferred headphones when available")
    func preferredAudioOutputRouting() {
        let manager = AudioDeviceManager.shared
        let builtInSpk = AudioDeviceInfo(
            id: 501,
            uid: "spk-builtin",
            name: "MacBook Pro Speakers",
            isInput: false,
            isOutput: true,
            transportType: .builtIn
        )
        let airPodsOut = AudioDeviceInfo(
            id: 502,
            uid: "airpods-pro-out",
            name: "AirPods Pro",
            isInput: false,
            isOutput: true,
            transportType: .bluetooth
        )

        manager.setTestState(
            availableInputs: [],
            availableOutputs: [builtInSpk, airPodsOut],
            currentOutput: builtInSpk
        )

        manager.setPreferredOutput(to: airPodsOut)
        #expect(manager.preferredOutputUID == "airpods-pro-out")
        #expect(manager.currentOutputDevice?.id == 502)

        // Switch to speakers, then check enforcement
        manager.selectOutputDevice(builtInSpk)
        #expect(manager.currentOutputDevice?.id == 501)

        manager.checkPreferredOutputIfNeeded()
        #expect(manager.currentOutputDevice?.id == 502)

        manager.setPreferredOutput(to: nil)
        #expect(manager.preferredOutputUID == nil)
    }

    @Test("Auto Bluetooth protection prevents AirPods from hijacking active USB microphone even without manual lock")
    func autoBluetoothProtectionRestoresUSBMic() {
        let manager = AudioDeviceManager.shared
        manager.unlockMicrophone()
        manager.autoProtectMicrophoneOnBluetooth = true

        let maonoMic = AudioDeviceInfo(
            id: 601,
            uid: "maono-caster-usb",
            name: "Maono USB Microphone",
            isInput: true,
            isOutput: false,
            transportType: .usb
        )
        let airPodsMic = AudioDeviceInfo(
            id: 602,
            uid: "airpods-pro-bt",
            name: "João's AirPods Pro",
            isInput: true,
            isOutput: false,
            transportType: .bluetooth
        )

        // Start with Maono active
        manager.setTestState(
            availableInputs: [maonoMic],
            availableOutputs: [],
            currentInput: maonoMic
        )
        #expect(manager.lastNonBluetoothInputDevice?.id == 601)

        // Simulate AirPods connecting and macOS switching default input to AirPods
        manager.setTestState(
            availableInputs: [maonoMic, airPodsMic],
            availableOutputs: [],
            currentInput: airPodsMic
        )
        #expect(manager.currentInputDevice?.id == 602)

        manager.enforceBluetoothMicProtectionIfNeeded()
        #expect(manager.currentInputDevice?.id == 601)
        #expect(manager.currentInputDevice?.name == "Maono USB Microphone")
    }

    @Test("Input volume adjustment updates gain and mute state")
    func inputVolumeAdjustment() {
        let manager = AudioDeviceManager.shared
        manager.setInputMuted(true)
        #expect(manager.isInputMuted)

        manager.setInputVolume(0.8)
        #expect(abs(manager.inputVolume - 0.8) < 0.001)
        #expect(!manager.isInputMuted)

        manager.setInputVolume(0.0)
        #expect(manager.inputVolume == 0.0)
        #expect(manager.isInputMuted)
    }

    @Test("Per-Application Volume Mixer updates and resets individual app volumes and mute states")
    func perAppVolumeMixerState() {
        let mixer = AudioProcessVolumeManager.shared
        let spotify = AudioAppSession(
            id: "com.spotify.client",
            pid: 1001,
            processObjectIDs: [9001],
            name: "Spotify",
            bundleID: "com.spotify.client",
            isRunningOutput: true,
            isRunningInput: false,
            volume: 1.0,
            isMuted: false
        )
        let discord = AudioAppSession(
            id: "com.hnc.Discord",
            pid: 1002,
            processObjectIDs: [9002],
            name: "Discord",
            bundleID: "com.hnc.Discord",
            isRunningOutput: true,
            isRunningInput: true,
            volume: 1.0,
            isMuted: false
        )

        mixer.setTestSessions([spotify, discord])
        #expect(mixer.activeSessions.count == 2)

        mixer.setVolume(0.45, for: "com.spotify.client")
        #expect(abs((mixer.activeSessions.first(where: { $0.id == "com.spotify.client" })?.volume ?? 0) - 0.45) < 0.001)

        mixer.toggleMute(for: "com.hnc.Discord")
        #expect(mixer.activeSessions.first(where: { $0.id == "com.hnc.Discord" })?.isMuted == true)

        mixer.resetAllToDefault()
        #expect(mixer.activeSessions.allSatisfy { !$0.isMuted && abs($0.volume - 1.0) < 0.001 })
        mixer.setTestSessions([])
    }

    @Test("Switching outputs freely works even when preferred output is connected")
    func freeOutputSwitchingWithPreferredOutputConnected() {
        let manager = AudioDeviceManager.shared
        manager.resetTestRoutingState()
        defer { manager.resetTestRoutingState() }

        let speakers = AudioDeviceInfo(
            id: 701,
            uid: "builtin-speakers",
            name: "MacBook Pro Speakers",
            isInput: false,
            isOutput: true,
            transportType: .builtIn
        )
        let headphones = AudioDeviceInfo(
            id: 702,
            uid: "wired-headphones",
            name: "External Headphones",
            isInput: false,
            isOutput: true,
            transportType: .builtIn
        )
        let airPodsOut = AudioDeviceInfo(
            id: 703,
            uid: "airpods-pro-out",
            name: "AirPods Pro",
            isInput: false,
            isOutput: true,
            transportType: .bluetooth
        )

        manager.preferredOutputUID = headphones.uid
        manager.preferredOutputName = headphones.name
        manager.autoSwitchPreferredOutput = true

        // Initial scan selects preferred headphones
        manager.simulateHALRefresh(
            outputs: [speakers, headphones, airPodsOut],
            inputs: [],
            defaultOutputID: speakers.id,
            defaultInputID: 0
        )
        #expect(manager.currentOutputDevice?.uid == headphones.uid)

        // User selects AirPods while preferred headphones stay connected
        manager.selectOutputDevice(airPodsOut)
        #expect(manager.currentOutputDevice?.uid == airPodsOut.uid)

        // Subsequent HAL refresh must NOT revert back to preferred headphones
        manager.simulateHALRefresh(
            outputs: [speakers, headphones, airPodsOut],
            inputs: [],
            defaultOutputID: airPodsOut.id,
            defaultInputID: 0
        )
        #expect(manager.currentOutputDevice?.uid == airPodsOut.uid)

        // Now pin AirPods as preferred, then switch to Speakers while AirPods stays connected
        manager.setPreferredOutput(to: airPodsOut)
        #expect(manager.preferredOutputUID == airPodsOut.uid)

        manager.selectOutputDevice(speakers)
        #expect(manager.currentOutputDevice?.uid == speakers.uid)

        manager.simulateHALRefresh(
            outputs: [speakers, headphones, airPodsOut],
            inputs: [],
            defaultOutputID: speakers.id,
            defaultInputID: 0
        )
        #expect(manager.currentOutputDevice?.uid == speakers.uid)
    }

    @Test("Auto-switch triggers when preferred output connects or active output unplugs")
    func autoSwitchOnPreferredConnectOrActiveDisconnect() {
        let manager = AudioDeviceManager.shared
        manager.resetTestRoutingState()
        defer { manager.resetTestRoutingState() }

        let speakers = AudioDeviceInfo(
            id: 711,
            uid: "builtin-speakers",
            name: "MacBook Pro Speakers",
            isInput: false,
            isOutput: true,
            transportType: .builtIn
        )
        let headphones = AudioDeviceInfo(
            id: 712,
            uid: "wired-headphones",
            name: "External Headphones",
            isInput: false,
            isOutput: true,
            transportType: .builtIn
        )
        let airPodsOut = AudioDeviceInfo(
            id: 713,
            uid: "airpods-pro-out",
            name: "AirPods Pro",
            isInput: false,
            isOutput: true,
            transportType: .bluetooth
        )

        manager.preferredOutputUID = airPodsOut.uid
        manager.preferredOutputName = airPodsOut.name
        manager.autoSwitchPreferredOutput = true

        // Initial scan without AirPods leaves current output on headphones
        manager.simulateHALRefresh(
            outputs: [speakers, headphones],
            inputs: [],
            defaultOutputID: headphones.id,
            defaultInputID: 0
        )
        #expect(manager.currentOutputDevice?.uid == headphones.uid)

        // AirPods connects -> auto-switches to AirPods
        manager.simulateHALRefresh(
            outputs: [speakers, headphones, airPodsOut],
            inputs: [],
            defaultOutputID: headphones.id,
            defaultInputID: 0
        )
        #expect(manager.currentOutputDevice?.uid == airPodsOut.uid)

        // User switches to wired headphones while AirPods stays connected -> stays on headphones
        manager.selectOutputDevice(headphones)
        #expect(manager.currentOutputDevice?.uid == headphones.uid)

        // Wired headphones unplug -> falls back to preferred AirPods
        manager.simulateHALRefresh(
            outputs: [speakers, airPodsOut],
            inputs: [],
            defaultOutputID: speakers.id,
            defaultInputID: 0
        )
        #expect(manager.currentOutputDevice?.uid == airPodsOut.uid)
    }

    @Test("AirPods output stays protected through HFP-to-A2DP bounce when mic protection fires")
    func airPodsOutputProtectedDuringMicProtection() {
        let manager = AudioDeviceManager.shared
        manager.resetTestRoutingState()
        defer { manager.resetTestRoutingState() }

        let headphones = AudioDeviceInfo(
            id: 721,
            uid: "wired-headphones",
            name: "External Headphones",
            isInput: false,
            isOutput: true,
            transportType: .builtIn
        )
        let airPodsOut = AudioDeviceInfo(
            id: 722,
            uid: "airpods-pro-out",
            name: "AirPods Pro",
            isInput: false,
            isOutput: true,
            transportType: .bluetooth
        )
        let usbMic = AudioDeviceInfo(
            id: 723,
            uid: "usb-maono-mic",
            name: "Maono USB Microphone",
            isInput: true,
            isOutput: false,
            transportType: .usb
        )
        let airPodsMic = AudioDeviceInfo(
            id: 724,
            uid: "airpods-pro-in",
            name: "AirPods Pro",
            isInput: true,
            isOutput: false,
            transportType: .bluetooth
        )

        manager.preferredOutputUID = headphones.uid
        manager.preferredOutputName = headphones.name
        manager.autoSwitchPreferredOutput = true
        manager.autoProtectMicrophoneOnBluetooth = true
        manager.lockMicrophone(to: usbMic)

        manager.simulateHALRefresh(
            outputs: [headphones],
            inputs: [usbMic],
            defaultOutputID: headphones.id,
            defaultInputID: usbMic.id
        )
        #expect(manager.currentOutputDevice?.uid == headphones.uid)
        #expect(manager.currentInputDevice?.uid == usbMic.uid)

        // User puts AirPods in ear: macOS switches both output and input to AirPods
        manager.simulateHALRefresh(
            outputs: [headphones, airPodsOut],
            inputs: [usbMic, airPodsMic],
            defaultOutputID: airPodsOut.id,
            defaultInputID: airPodsMic.id
        )
        // Output moves to AirPods (not stolen back by preferred headphones), input restored to USB mic
        #expect(manager.currentOutputDevice?.uid == airPodsOut.uid)
        #expect(manager.currentInputDevice?.uid == usbMic.uid)

        // Simulate coreaudiod bouncing default output back to headphones during HFP->A2DP transition
        manager.simulateHALRefresh(
            outputs: [headphones, airPodsOut],
            inputs: [usbMic, airPodsMic],
            defaultOutputID: headphones.id,
            defaultInputID: usbMic.id
        )
        #expect(manager.currentOutputDevice?.uid == airPodsOut.uid)
    }

    @Test("Enabling isMicrophoneLocked populates lockedMicrophoneUID automatically when nil")
    func enablingMicrophoneLockPopulatesDefaultUID() {
        let manager = AudioDeviceManager.shared
        manager.resetTestRoutingState()
        defer { manager.resetTestRoutingState() }

        let usbMic = AudioDeviceInfo(
            id: 731,
            uid: "usb-maono-mic",
            name: "Maono USB Microphone",
            isInput: true,
            isOutput: false,
            transportType: .usb
        )
        let builtInMic = AudioDeviceInfo(
            id: 732,
            uid: "builtin-mic",
            name: "MacBook Pro Microphone",
            isInput: true,
            isOutput: false,
            transportType: .builtIn
        )

        manager.setTestState(
            availableInputs: [usbMic, builtInMic],
            availableOutputs: [],
            currentInput: usbMic
        )
        #expect(manager.lockedMicrophoneUID == nil)

        manager.isMicrophoneLocked = true
        #expect(manager.lockedMicrophoneUID == usbMic.uid)
        #expect(manager.lockedMicrophoneName == usbMic.name)
        #expect(manager.isCurrentMicrophoneLocked)
    }

    @Test("Manual Bluetooth mic selection is respected when unlocked and overridden when locked")
    func manualBluetoothMicSelectionRespectsLockState() {
        let manager = AudioDeviceManager.shared
        manager.resetTestRoutingState()
        defer { manager.resetTestRoutingState() }

        let usbMic = AudioDeviceInfo(
            id: 741,
            uid: "usb-maono-mic",
            name: "Maono USB Microphone",
            isInput: true,
            isOutput: false,
            transportType: .usb
        )
        let airPodsMic = AudioDeviceInfo(
            id: 742,
            uid: "airpods-pro-in",
            name: "AirPods Pro",
            isInput: true,
            isOutput: false,
            transportType: .bluetooth
        )

        manager.autoProtectMicrophoneOnBluetooth = true
        manager.isMicrophoneLocked = false
        manager.setTestState(
            availableInputs: [usbMic, airPodsMic],
            availableOutputs: [],
            currentInput: usbMic
        )

        // User manually selects AirPods mic while unlocked -> respected
        manager.selectInputDevice(airPodsMic)
        manager.enforceBluetoothMicProtectionIfNeeded()
        #expect(manager.currentInputDevice?.uid == airPodsMic.uid)

        manager.simulateHALRefresh(
            outputs: [],
            inputs: [usbMic, airPodsMic],
            defaultOutputID: 0,
            defaultInputID: airPodsMic.id
        )
        #expect(manager.currentInputDevice?.uid == airPodsMic.uid)

        // Lock mic to USB mic -> AirPods mic is overridden back to USB mic
        manager.lockMicrophone(to: usbMic)
        #expect(manager.currentInputDevice?.uid == usbMic.uid)

        manager.simulateHALRefresh(
            outputs: [],
            inputs: [usbMic, airPodsMic],
            defaultOutputID: 0,
            defaultInputID: airPodsMic.id
        )
        #expect(manager.currentInputDevice?.uid == usbMic.uid)
    }

    @Test("AudioProcessVolumeManager updates tap output device UID when output device changes")
    func processVolumeTapTracksOutputDeviceChanges() {
        let deviceManager = AudioDeviceManager.shared
        let mixer = AudioProcessVolumeManager.shared
        deviceManager.resetTestRoutingState()
        mixer.setTestSessions([])
        defer {
            mixer.setTestSessions([])
            deviceManager.resetTestRoutingState()
        }

        let headphones = AudioDeviceInfo(
            id: 751,
            uid: "wired-headphones",
            name: "External Headphones",
            isInput: false,
            isOutput: true,
            transportType: .builtIn
        )
        let airPodsOut = AudioDeviceInfo(
            id: 752,
            uid: "airpods-pro-out",
            name: "AirPods Pro",
            isInput: false,
            isOutput: true,
            transportType: .bluetooth
        )
        let speakers = AudioDeviceInfo(
            id: 753,
            uid: "builtin-speakers",
            name: "MacBook Pro Speakers",
            isInput: false,
            isOutput: true,
            transportType: .builtIn
        )

        deviceManager.setTestState(
            availableInputs: [],
            availableOutputs: [headphones, airPodsOut, speakers],
            currentOutput: headphones
        )

        let spotify = AudioAppSession(
            id: "com.spotify.client",
            pid: 2001,
            processObjectIDs: [9101],
            name: "Spotify",
            bundleID: "com.spotify.client",
            isRunningOutput: true,
            isRunningInput: false,
            volume: 1.0,
            isMuted: false
        )
        mixer.setTestSessions([spotify])
        mixer.setVolume(0.55, for: "com.spotify.client")
        #expect(mixer.sessionTapOutputUIDs["com.spotify.client"] == headphones.uid)

        deviceManager.selectOutputDevice(airPodsOut)
        #expect(mixer.sessionTapOutputUIDs["com.spotify.client"] == airPodsOut.uid)

        deviceManager.selectOutputDevice(speakers)
        #expect(mixer.sessionTapOutputUIDs["com.spotify.client"] == speakers.uid)
    }

    @Test("Process PID indexing safely ignores invalid PIDs (-1/0) and deduplicates colliding PIDs")
    func processPIDIndexingHandlesNegativeAndDuplicatePIDs() {
        let entries: [(pid_t, String)] = [
            (-1, "launch-pending-a"),
            (-1, "launch-pending-b"),
            (0, "kernel"),
            (4242, "helper-process"),
            (4242, "regular-host"),
            (9001, "spotify")
        ]

        let pidMap = AudioProcessVolumeManager.buildPIDMap(entries) { first, second in
            second == "regular-host" ? second : first
        }

        #expect(pidMap[-1] == nil)
        #expect(pidMap[0] == nil)
        #expect(pidMap[4242] == "regular-host")
        #expect(pidMap[9001] == "spotify")
        #expect(pidMap.count == 2)

        let liveIndex = AudioProcessVolumeManager.indexRunningApplications(NSWorkspace.shared.runningApplications)
        #expect(liveIndex.byPID.keys.allSatisfy { $0 > 0 })
    }

    @Test("Bundle ID normalization strips nested helper suffixes and maps WebKit to Safari")
    func bundleIDNormalizationStripsNestedSuffixes() {
        #expect(
            AudioProcessVolumeManager.normalizeBundleID("com.google.Chrome.helper.renderer") == "com.google.Chrome"
        )
        #expect(
            AudioProcessVolumeManager.normalizeBundleID("com.apple.WebKit.GPU") == "com.apple.Safari"
        )
        #expect(
            AudioProcessVolumeManager.normalizeBundleID("com.apple.WebKit.WebContent") == "com.apple.Safari"
        )
        #expect(
            AudioProcessVolumeManager.normalizeBundleID("com.hnc.Discord.Helper.Plugin") == "com.hnc.Discord"
        )
        #expect(
            AudioProcessVolumeManager.normalizeBundleID("com.spotify.client") == "com.spotify.client"
        )
    }

    @Test("Process object ID normalization deduplicates and sorts deterministically")
    func processObjectIDsAreNormalizedDeterministically() {
        let normalized = AudioProcessVolumeManager.normalizedProcessObjectIDs([42, 12, 42, 7, 12, 99])
        #expect(normalized == [7, 12, 42, 99])
        #expect(AudioProcessVolumeManager.normalizedProcessObjectIDs([]) == [])
    }

    @Test("Per-application volume is strictly clamped to 0%...100% and clears custom state at 100%")
    func perAppVolumeClampedAt100Percent() {
        let mixer = AudioProcessVolumeManager.shared
        let music = AudioAppSession(
            id: "com.apple.Music",
            pid: 3001,
            processObjectIDs: [9201],
            name: "Music",
            bundleID: "com.apple.Music",
            isRunningOutput: true,
            isRunningInput: false,
            volume: 1.0,
            isMuted: false
        )
        mixer.setTestSessions([music])
        defer { mixer.setTestSessions([]) }

        mixer.setVolume(1.5, for: "com.apple.Music")
        #expect(abs((mixer.activeSessions.first?.volume ?? 0) - 1.0) < 0.001)
        #expect(!mixer.hasCustomAdjustments)

        mixer.setVolume(-0.25, for: "com.apple.Music")
        #expect((mixer.activeSessions.first?.volume ?? 1) == 0.0)
        #expect(mixer.hasCustomAdjustments)

        mixer.setVolume(0.75, for: "com.apple.Music")
        #expect(abs((mixer.activeSessions.first?.volume ?? 0) - 0.75) < 0.001)
        #expect(mixer.hasCustomAdjustments)

        mixer.setVolume(1.0, for: "com.apple.Music")
        #expect(abs((mixer.activeSessions.first?.volume ?? 0) - 1.0) < 0.001)
        #expect(!mixer.hasCustomAdjustments)

        let gainState = ProcessTapGainState()
        gainState.update(gain: 1.8, muted: false)
        #expect(abs(gainState.currentEffectiveGain() - 1.0) < 0.001)
        gainState.update(gain: 0.6, muted: true)
        #expect(gainState.currentEffectiveGain() == 0.0)
    }

    @Test("AudioVolumeManager reference-counted monitoring stays active until last client stops")
    func volumeManagerReferenceCountedMonitoring() {
        let manager = AudioVolumeManager.shared
        manager.stopMonitoring(client: "systemHUD")
        manager.stopMonitoring(client: "AudioControlView")
        manager.stopMonitoring(client: "NotchAudioMixerView")

        manager.startMonitoring(client: "AudioControlView")
        #expect(manager.isMonitoring)

        manager.startMonitoring(client: "NotchAudioMixerView")
        #expect(manager.isMonitoring)

        manager.stopMonitoring(client: "AudioControlView")
        #expect(manager.isMonitoring)

        manager.stopMonitoring(client: "NotchAudioMixerView")
        #expect(!manager.isMonitoring)
    }

    @Test("Lock-free AudioMeterStorage stores, reads, and resets levels safely")
    func atomicAudioMeterStorage() {
        let storage = AudioMeterStorage()
        #expect(storage.get() == 0.0)
        storage.set(0.64)
        #expect(abs(storage.get() - 0.64) < 0.0001)
        storage.reset()
        #expect(storage.get() == 0.0)
    }

    @Test("Per-App Output Routing assigns custom output per app and survives default output changes")
    func perAppOutputRouting() {
        let deviceManager = AudioDeviceManager.shared
        let mixer = AudioProcessVolumeManager.shared
        deviceManager.resetTestRoutingState()
        mixer.setTestSessions([])
        defer {
            mixer.setTestSessions([])
            deviceManager.resetTestRoutingState()
        }

        let speakers = AudioDeviceInfo(id: 801, uid: "spk-homepod", name: "HomePod", isInput: false, isOutput: true, transportType: .airPlay)
        let headphones = AudioDeviceInfo(id: 802, uid: "airpods-max", name: "AirPods Max", isInput: false, isOutput: true, transportType: .bluetooth)
        let builtIn = AudioDeviceInfo(id: 803, uid: "mac-speakers", name: "MacBook Speakers", isInput: false, isOutput: true, transportType: .builtIn)

        deviceManager.setTestState(availableInputs: [], availableOutputs: [speakers, headphones, builtIn], currentOutput: builtIn)

        let spotify = AudioAppSession(id: "com.spotify.client", pid: 3001, processObjectIDs: [9301], name: "Spotify", bundleID: "com.spotify.client", isRunningOutput: true, isRunningInput: false, volume: 1.0, isMuted: false)
        let zoom = AudioAppSession(id: "us.zoom.xos", pid: 3002, processObjectIDs: [9302], name: "Zoom", bundleID: "us.zoom.xos", isRunningOutput: true, isRunningInput: true, volume: 1.0, isMuted: false)
        mixer.setTestSessions([spotify, zoom])

        mixer.setOutputDevice(speakers.uid, for: spotify.id)
        mixer.setOutputDevice(headphones.uid, for: zoom.id)

        #expect(mixer.sessionTapOutputUIDs[spotify.id] == speakers.uid)
        #expect(mixer.sessionTapOutputUIDs[zoom.id] == headphones.uid)
        #expect(mixer.hasCustomAdjustments)

        // Switching system default output must not override custom-routed apps
        deviceManager.selectOutputDevice(headphones)
        #expect(mixer.sessionTapOutputUIDs[spotify.id] == speakers.uid)
        #expect(mixer.sessionTapOutputUIDs[zoom.id] == headphones.uid)

        // Clearing custom route removes tap when volume is 100%
        mixer.setOutputDevice(nil, for: spotify.id)
        #expect(mixer.sessionTapOutputUIDs[spotify.id] == nil)
    }

    @Test("Smart Auto-Ducking lowers media apps during calls and restores afterwards")
    func smartAutoDuckingInCalls() {
        let mixer = AudioProcessVolumeManager.shared
        let ducking = AudioAutoDuckingManager.shared
        ducking.resetForTests()
        mixer.setTestSessions([])
        defer {
            ducking.resetForTests()
            mixer.setTestSessions([])
        }

        ducking.isEnabled = true
        ducking.duckingLevel = 0.20

        let spotify = AudioAppSession(id: "com.spotify.client", pid: 3101, processObjectIDs: [9401], name: "Spotify", bundleID: "com.spotify.client", isRunningOutput: true, isRunningInput: false, volume: 0.80, isMuted: false)
        let zoomIdle = AudioAppSession(id: "us.zoom.xos", pid: 3102, processObjectIDs: [9402], name: "Zoom", bundleID: "us.zoom.xos", isRunningOutput: true, isRunningInput: false, volume: 1.0, isMuted: false)

        mixer.setTestSessions([spotify, zoomIdle])
        ducking.evaluateSessions(mixer.activeSessions)
        #expect(!ducking.isDuckingActive)
        #expect(abs(mixer.effectiveVolume(for: spotify) - 0.80) < 0.001)

        // Zoom activates microphone -> Spotify ducks to 0.80 * 0.20 = 0.16, Zoom stays at 1.0
        let zoomCall = AudioAppSession(id: "us.zoom.xos", pid: 3102, processObjectIDs: [9402], name: "Zoom", bundleID: "us.zoom.xos", isRunningOutput: true, isRunningInput: true, volume: 1.0, isMuted: false)
        mixer.setTestSessions([spotify, zoomCall])
        ducking.evaluateSessions(mixer.activeSessions)
        #expect(ducking.isDuckingActive)
        #expect(ducking.duckedSessionIDs.contains("com.spotify.client"))
        #expect(!ducking.duckedSessionIDs.contains("us.zoom.xos"))
        #expect(abs(mixer.effectiveVolume(for: spotify) - 0.16) < 0.005)
        #expect(abs(mixer.effectiveVolume(for: zoomCall) - 1.0) < 0.001)

        // Call ends -> Spotify restores smoothly to 0.80
        mixer.setTestSessions([spotify, zoomIdle])
        ducking.evaluateSessions(mixer.activeSessions)
        #expect(!ducking.isDuckingActive)
        #expect(abs(mixer.effectiveVolume(for: spotify) - 0.80) < 0.001)
    }

    @Test("Automatic Audio Profiles apply output, mic lock, EQ, and media volume then restore cleanly")
    func automaticAudioProfilesLifecycle() {
        let deviceManager = AudioDeviceManager.shared
        let mixer = AudioProcessVolumeManager.shared
        let eq = AudioEqualizerEngine.shared
        let profiles = AudioProfileManager.shared

        deviceManager.resetTestRoutingState()
        mixer.setTestSessions([])
        eq.resetForTests()
        profiles.resetForTests()
        defer {
            profiles.resetForTests()
            eq.resetForTests()
            mixer.setTestSessions([])
            deviceManager.resetTestRoutingState()
        }

        let speakers = AudioDeviceInfo(id: 811, uid: "spk-mac", name: "MacBook Speakers", isInput: false, isOutput: true, transportType: .builtIn)
        let headphones = AudioDeviceInfo(id: 812, uid: "hp-bt", name: "AirPods Pro", isInput: false, isOutput: true, transportType: .bluetooth)
        let usbMic = AudioDeviceInfo(id: 813, uid: "usb-mic", name: "Maono USB", isInput: true, isOutput: false, transportType: .usb)
        let builtInMic = AudioDeviceInfo(id: 814, uid: "builtin-mic", name: "MacBook Mic", isInput: true, isOutput: false, transportType: .builtIn)

        deviceManager.setTestState(availableInputs: [usbMic, builtInMic], availableOutputs: [speakers, headphones], currentInput: builtInMic, currentOutput: speakers)

        let spotify = AudioAppSession(id: "com.spotify.client", pid: 3201, processObjectIDs: [9501], name: "Spotify", bundleID: "com.spotify.client", isRunningOutput: true, isRunningInput: false, volume: 1.0, isMuted: false)
        let zoomCall = AudioAppSession(id: "us.zoom.xos", pid: 3202, processObjectIDs: [9502], name: "Zoom", bundleID: "us.zoom.xos", isRunningOutput: true, isRunningInput: true, volume: 1.0, isMuted: false)
        mixer.setTestSessions([spotify, zoomCall])

        var meetingProfile = AudioProfile(
            name: "Reunião",
            isEnabled: true,
            triggerBundleIDs: ["us.zoom.xos"],
            triggerOnlyWhenMicActive: true,
            outputDeviceUID: headphones.uid,
            inputDeviceUID: usbMic.uid,
            lockMicrophone: true,
            microphoneMode: .voiceIsolation,
            mediaAppsVolume: 0.20,
            eqPreset: .voicePodcast
        )
        profiles.addProfile(meetingProfile)
        profiles.evaluateContext(sessions: [spotify, zoomCall], runningBundleIDs: ["com.spotify.client", "us.zoom.xos"])

        #expect(profiles.activeProfileID == meetingProfile.id)
        #expect(deviceManager.currentOutputDevice?.uid == headphones.uid)
        #expect(deviceManager.currentInputDevice?.uid == usbMic.uid)
        #expect(deviceManager.isMicrophoneLocked)
        #expect(eq.isEQEnabled && eq.selectedPreset == .voicePodcast)
        #expect(abs(mixer.effectiveVolume(for: spotify) - 0.20) < 0.005)

        // Zoom closes -> previous state restores
        meetingProfile.isEnabled = false
        profiles.evaluateContext(sessions: [spotify], runningBundleIDs: ["com.spotify.client"])
        #expect(profiles.activeProfileID == nil)
        #expect(deviceManager.currentOutputDevice?.uid == speakers.uid)
        #expect(!deviceManager.isMicrophoneLocked)
        #expect(!eq.isEQEnabled)
        #expect(abs(mixer.effectiveVolume(for: spotify) - 1.0) < 0.005)
    }

    @Test("vDSP Equalizer, Stereo Balance, and Mono Downmix process audio buffers accurately")
    func vdspEqualizerBalanceAndMono() {
        let eq = AudioEqualizerEngine.shared
        let deviceManager = AudioDeviceManager.shared
        eq.resetForTests()
        deviceManager.resetTestRoutingState()
        defer {
            eq.resetForTests()
            deviceManager.resetTestRoutingState()
        }

        let airPods = AudioDeviceInfo(id: 821, uid: "airpods-one-ear", name: "AirPods Pro", isInput: false, isOutput: true, transportType: .bluetooth)
        deviceManager.setTestState(availableInputs: [], availableOutputs: [airPods], currentOutput: airPods)

        // Biquad coefficients have 5 values per band (10 bands = 50 coefficients)
        let coeffs = AudioBiquadDSPProcessor.biquadCoefficients(gainsDB: AudioEQPreset.bassBoost.defaultBandGainsDB, sampleRate: 48_000)
        #expect(coeffs.count == 50)
        #expect(coeffs.allSatisfy { $0.isFinite })

        // Balance gains calculation
        let leftOnly = AudioBiquadDSPProcessor.balanceGains(for: -1.0)
        #expect(abs(leftOnly.left - 1.0) < 0.001 && abs(leftOnly.right) < 0.001)
        let rightOnly = AudioBiquadDSPProcessor.balanceGains(for: 1.0)
        #expect(abs(rightOnly.left) < 0.001 && abs(rightOnly.right - 1.0) < 0.001)

        // Mono Downmix averages L and R channels: (0.8 + 0.2) * 0.5 = 0.5 on both channels
        let processor = AudioBiquadDSPProcessor(sampleRate: 48_000)
        processor.update(snapshot: AudioDSPSnapshot(isMonoDownmix: true))
        var left: [Float] = [0.8, 0.8, 0.8, 0.8]
        var right: [Float] = [0.2, 0.2, 0.2, 0.2]
        left.withUnsafeMutableBufferPointer { lBuf in
            right.withUnsafeMutableBufferPointer { rBuf in
                processor.processStereoPlanar(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: 4)
            }
        }
        #expect(abs(left[0] - 0.5) < 0.001)
        #expect(abs(right[0] - 0.5) < 0.001)

        // Per-output balance & mono persistence on AudioEqualizerEngine
        eq.setBalance(-0.4, for: airPods.uid)
        eq.setMonoDownmix(true, for: airPods.uid)
        #expect(abs(eq.currentBalance - (-0.4)) < 0.001)
        #expect(eq.isCurrentOutputMono)

        eq.resetBalanceAndMono(for: airPods.uid)
        #expect(abs(eq.currentBalance) < 0.001)
        #expect(!eq.isCurrentOutputMono)
    }

    @Test("Push-to-Talk, Push-to-Mute, Double-Tap Toggle, and Notch indicator work accurately")
    func pushToTalkModesAndNotchIndicator() {
        let ptt = PushToTalkManager.shared
        let audio = AudioDeviceManager.shared
        ptt.resetForTests()
        audio.setInputMuted(false)
        defer {
            ptt.resetForTests()
            audio.setInputMuted(false)
        }

        // Push-to-Talk mutes by default, unmutes while held, re-mutes on release
        ptt.mode = .pushToTalk
        #expect(audio.isInputMuted)
        #expect(ptt.shouldShowNotchIndicator)
        #expect(LiveActivityKind.pushToTalk.destinationTab == .audio)

        ptt.handleKeyPressed()
        #expect(ptt.isHotkeyHeld)
        #expect(!audio.isInputMuted)

        ptt.handleKeyReleased()
        #expect(!ptt.isHotkeyHeld)
        #expect(audio.isInputMuted)

        // Push-to-Mute mutes while held and restores previous unmuted state on release
        ptt.mode = .pushToMute
        audio.setInputMuted(false)
        ptt.handleKeyPressed()
        #expect(audio.isInputMuted)
        ptt.handleKeyReleased()
        #expect(!audio.isInputMuted)

        // Double-Tap Toggle flips mute state on second press within window
        ptt.mode = .doubleTapToggle
        audio.setInputMuted(false)
        ptt.handleKeyPressed()
        #expect(!audio.isInputMuted)
        ptt.handleKeyPressed()
        #expect(audio.isInputMuted)
    }

    @Test("AudioVolumeManager remembers and restores volume per output device UID")
    func rememberVolumePerOutputDevice() {
        let volumeManager = AudioVolumeManager.shared
        let deviceManager = AudioDeviceManager.shared
        volumeManager.resetRememberedVolumesForTests()
        deviceManager.resetTestRoutingState()
        defer {
            volumeManager.resetRememberedVolumesForTests()
            deviceManager.resetTestRoutingState()
        }

        let speakers = AudioDeviceInfo(id: 831, uid: "mac-spk", name: "MacBook Speakers", isInput: false, isOutput: true, transportType: .builtIn)
        let airPods = AudioDeviceInfo(id: 832, uid: "airpods-pro", name: "AirPods Pro", isInput: false, isOutput: true, transportType: .bluetooth)
        let hdmi = AudioDeviceInfo(id: 833, uid: "hdmi-monitor", name: "LG 4K HDMI", isInput: false, isOutput: true, transportType: .hdmi)

        deviceManager.setTestState(availableInputs: [], availableOutputs: [speakers, airPods, hdmi], currentOutput: speakers)
        volumeManager.handleOutputDeviceChanged(to: speakers.id, uid: speakers.uid)
        volumeManager.setVolume(0.35)

        deviceManager.setTestState(availableInputs: [], availableOutputs: [speakers, airPods, hdmi], currentOutput: airPods)
        volumeManager.handleOutputDeviceChanged(to: airPods.id, uid: airPods.uid)
        volumeManager.setVolume(0.60)

        deviceManager.setTestState(availableInputs: [], availableOutputs: [speakers, airPods, hdmi], currentOutput: hdmi)
        volumeManager.handleOutputDeviceChanged(to: hdmi.id, uid: hdmi.uid)
        volumeManager.setVolume(0.80)

        // Switch back to MacBook Speakers -> restores 35%
        volumeManager.handleOutputDeviceChanged(to: speakers.id, uid: speakers.uid)
        #expect(abs(volumeManager.currentVolume - 0.35) < 0.005)

        // Switch to AirPods -> restores 60%
        volumeManager.handleOutputDeviceChanged(to: airPods.id, uid: airPods.uid)
        #expect(abs(volumeManager.currentVolume - 0.60) < 0.005)

        // Switch to HDMI -> restores 80%
        volumeManager.handleOutputDeviceChanged(to: hdmi.id, uid: hdmi.uid)
        #expect(abs(volumeManager.currentVolume - 0.80) < 0.005)
    }

    @Test("MultiOutputManager creates temporary Multi-Output device with independent sub-device volume control")
    func multiOutputAudioSharing() {
        let multi = MultiOutputManager.shared
        let deviceManager = AudioDeviceManager.shared
        multi.resetForTests()
        deviceManager.resetTestRoutingState()
        defer {
            multi.resetForTests()
            deviceManager.resetTestRoutingState()
        }

        let airPods = AudioDeviceInfo(id: 841, uid: "ap-share", name: "AirPods Pro", isInput: false, isOutput: true, transportType: .bluetooth)
        let speakers = AudioDeviceInfo(id: 842, uid: "spk-share", name: "MacBook Speakers", isInput: false, isOutput: true, transportType: .builtIn)
        deviceManager.setTestState(availableInputs: [], availableOutputs: [airPods, speakers], currentOutput: speakers)

        // Requires at least 2 devices
        multi.toggleDeviceSelection(airPods.uid)
        #expect(!multi.canStart)
        #expect(!multi.startMultiOutput())

        multi.toggleDeviceSelection(speakers.uid)
        #expect(multi.canStart)
        #expect(multi.startMultiOutput())
        #expect(multi.isActive)
        #expect(multi.activeSubDevices.count == 2)

        // Independent volume & mute per sub-device
        multi.setSubDeviceVolume(0.40, for: airPods.uid)
        multi.toggleSubDeviceMute(for: speakers.uid)
        #expect(abs((multi.activeSubDevices.first(where: { $0.id == airPods.uid })?.volume ?? 0) - 0.40) < 0.001)
        #expect(multi.activeSubDevices.first(where: { $0.id == speakers.uid })?.isMuted == true)

        // Stopping cleans up and restores previous output
        multi.stopMultiOutput(restorePreviousOutput: true)
        #expect(!multi.isActive)
        #expect(multi.activeSubDevices.isEmpty)
        #expect(deviceManager.currentOutputDevice?.uid == speakers.uid)
    }
}
