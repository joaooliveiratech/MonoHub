import SwiftUI
import AppKit

private enum AudioControlSectionID: String, CaseIterable, Identifiable {
    case perAppMixer
    case outputDevice
    case equalizer
    case autoDucking
    case profiles
    case pushToTalk
    case multiOutput
    case microphone

    var id: String { rawValue }
}

struct AudioControlView: View {
    @Bindable private var audioManager = AudioDeviceManager.shared
    private let notchPrefs = NotchPreferences.shared
    @Bindable private var volumeManager = AudioVolumeManager.shared
    private let processMixer = AudioProcessVolumeManager.shared
    private let eqEngine = AudioEqualizerEngine.shared
    private let duckingManager = AudioAutoDuckingManager.shared

    @State private var expandedSections: Set<AudioControlSectionID> = []
    @State private var filterText = ""

    init() {}

    var body: some View {
        VStack(spacing: 0) {
            HubModuleHeader(
                title: localized("Audio Control"),
                subtitle: localized("CoreAudio routing, per-app volume mixer, equalizer, auto-ducking, and microphone controls."),
                systemImage: "speaker.wave.3.fill",
                tint: .cyan
            ) {
                HStack(spacing: 8) {
                    StatusBadge(
                        volumeManager.isMuted ? localized("Muted") : "\(Int(round(volumeManager.currentVolume * 100)))%",
                        icon: volumeManager.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        color: volumeManager.isMuted ? .red : .cyan
                    )
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    masterOverviewCard

                    HubAccordionSection(
                        title: localized("Per-App Volume Mixer"),
                        subtitle: localized("Adjust volume and mute state individually for each active application."),
                        badgeText: "\(processMixer.activeSessions.count)",
                        badgeColor: .blue,
                        systemImage: "slider.horizontal.3",
                        tint: .blue,
                        isExpanded: $expandedSections.contains(.perAppMixer)
                    ) {
                        perAppVolumeMixerCard
                    }

                    HubAccordionSection(
                        title: localized("Output Device & Balance"),
                        subtitle: localized("Select active output, adjust master volume, stereo balance, and preferred device."),
                        badgeText: audioManager.currentOutputDevice?.name,
                        badgeColor: .cyan,
                        systemImage: "hifispeaker.fill",
                        tint: .cyan,
                        isExpanded: $expandedSections.contains(.outputDevice)
                    ) {
                        outputDeviceControlCard
                    }

                    HubAccordionSection(
                        title: localized("Audio Equalizer"),
                        subtitle: localized("Multi-band EQ presets and custom frequency response shaping."),
                        badgeText: eqEngine.isEQEnabled ? localized("Active") : localized("Off"),
                        badgeColor: eqEngine.isEQEnabled ? .purple : .secondary,
                        systemImage: "waveform.path.ecg",
                        tint: .purple,
                        isExpanded: $expandedSections.contains(.equalizer)
                    ) {
                        AudioEqualizerCard()
                    }

                    HubAccordionSection(
                        title: localized("Auto-Ducking"),
                        subtitle: localized("Automatically lower background media volume during calls or voice chat."),
                        badgeText: duckingManager.isEnabled ? localized("Active") : localized("Off"),
                        badgeColor: duckingManager.isEnabled ? .orange : .secondary,
                        systemImage: "waveform.badge.minus",
                        tint: .orange,
                        isExpanded: $expandedSections.contains(.autoDucking)
                    ) {
                        AudioAutoDuckingCard()
                    }

                    HubAccordionSection(
                        title: localized("Audio Profiles"),
                        subtitle: localized("Save and switch complete input/output/volume routing presets in one click."),
                        badgeText: localized("Presets"),
                        badgeColor: .indigo,
                        systemImage: "person.2.wave.2.fill",
                        tint: .indigo,
                        isExpanded: $expandedSections.contains(.profiles)
                    ) {
                        AudioProfilesCard()
                    }

                    HubAccordionSection(
                        title: localized("Push-to-Talk & Mic Hotkey"),
                        subtitle: localized("Hold a global shortcut to unmute or toggle your microphone instantly."),
                        badgeText: localized("Shortcut"),
                        badgeColor: .pink,
                        systemImage: "mic.badge.plus",
                        tint: .pink,
                        isExpanded: $expandedSections.contains(.pushToTalk)
                    ) {
                        PushToTalkCard()
                    }

                    HubAccordionSection(
                        title: localized("Multi-Output Sharing"),
                        subtitle: localized("Combine multiple audio devices to play synchronized audio simultaneously."),
                        badgeText: localized("Multi-Output"),
                        badgeColor: .teal,
                        systemImage: "airplayaudio",
                        tint: .teal,
                        isExpanded: $expandedSections.contains(.multiOutput)
                    ) {
                        MultiOutputSharingCard()
                    }

                    HubAccordionSection(
                        title: localized("Microphone & Input"),
                        subtitle: localized("Select input device, monitor live audio level, and adjust input gain."),
                        badgeText: audioManager.currentInputDevice?.name,
                        badgeColor: .green,
                        systemImage: "mic.fill",
                        tint: .green,
                        isExpanded: $expandedSections.contains(.microphone)
                    ) {
                        microphoneControlCard
                    }
                }
                .padding(HubMetrics.pagePadding)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                AccordionExpandToolbarButton(expandedSections: $expandedSections)
            }
        }
        .accordionFilter($filterText)
        .onAppear {
            audioManager.startMonitoring(client: "AudioControlView")
            audioManager.refreshDevices()
            audioManager.startMetering(consumer: "AudioControlView")
            volumeManager.startMonitoring(client: "AudioControlView")
            processMixer.startMonitoring(client: "AudioControlView")
        }
        .onDisappear {
            audioManager.stopMetering(consumer: "AudioControlView")
            processMixer.stopMonitoring(client: "AudioControlView")
            volumeManager.stopMonitoring(client: "AudioControlView")
            audioManager.stopMonitoring(client: "AudioControlView")
        }
    }

    private var masterOverviewCard: some View {
        HStack(spacing: 14) {
            outputQuickOverviewTile
            inputQuickOverviewTile
        }
        .hubCard(padding: 14)
    }

    private var outputQuickOverviewTile: some View {
        HStack(spacing: 12) {
            HubIcon(
                systemName: audioManager.currentOutputDevice?.iconName ?? "speaker.wave.2.fill",
                tint: volumeManager.isMuted ? .red : .cyan,
                size: 40
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(localized("Active Output"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if audioManager.isCurrentOutputPreferred {
                        StatusBadge(localized("Default"), color: .cyan)
                    }
                }

                Menu {
                    if audioManager.availableOutputDevices.isEmpty {
                        Text(localized("No output devices"))
                    } else {
                        ForEach(audioManager.availableOutputDevices) { device in
                            Button {
                                audioManager.selectOutputDevice(device)
                            } label: {
                                HStack {
                                    Image(systemName: device.iconName)
                                    Text(device.name)
                                    if audioManager.isCurrentOutput(device) {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(audioManager.currentOutputDevice?.name ?? localized("System Output"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button {
                        volumeManager.toggleMute()
                    } label: {
                        Image(systemName: volumeManager.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(volumeManager.isMuted ? Color.red : Color.primary)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)

                    Slider(
                        value: Binding(
                            get: { Double(volumeManager.isMuted ? 0 : volumeManager.currentVolume) },
                            set: { volumeManager.setVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .controlSize(.small)

                    Text("\(Int(round((volumeManager.isMuted ? 0 : volumeManager.currentVolume) * 100)))%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.fill.quaternary)
        )
    }

    private var inputQuickOverviewTile: some View {
        HStack(spacing: 12) {
            HubIcon(
                systemName: audioManager.isInputMuted ? "mic.slash.fill" : "mic.fill",
                tint: audioManager.isInputMuted ? .red : .green,
                size: 40
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(localized("Active Microphone"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if audioManager.isMicrophoneLocked {
                        StatusBadge(localized("Locked Default"), icon: "lock.fill", color: .green)
                    }
                }

                Menu {
                    if audioManager.availableInputDevices.isEmpty {
                        Text(localized("No microphones detected"))
                    } else {
                        ForEach(audioManager.availableInputDevices) { device in
                            Button {
                                audioManager.selectInputDevice(device, updateLockIfLocked: true)
                            } label: {
                                HStack {
                                    Image(systemName: device.iconName)
                                    Text(device.name)
                                    if audioManager.isCurrentInput(device) {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(audioManager.currentInputDevice?.name ?? localized("No Microphone"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button {
                        audioManager.toggleInputMute()
                    } label: {
                        Image(systemName: audioManager.isInputMuted ? "mic.slash.fill" : "mic.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(audioManager.isInputMuted ? Color.red : Color.green)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)

                    Slider(
                        value: Binding(
                            get: { Double(audioManager.isInputMuted ? 0 : audioManager.inputVolume) },
                            set: { audioManager.setInputVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .controlSize(.small)

                    Text("\(Int(round((audioManager.isInputMuted ? 0 : audioManager.inputVolume) * 100)))%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.fill.quaternary)
        )
    }

    private var perAppVolumeMixerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                HubIcon(
                    systemName: "slider.horizontal.below.square.and.square.filled",
                    tint: .orange,
                    size: 38
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(localized("Per-Application Volume Mixer"))
                        .font(.headline)
                    Text(localized("Control individual volume (0% to 100%) and mute for each app playing or capturing audio."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if processMixer.hasCustomAdjustments {
                    Button {
                        processMixer.resetAllToDefault()
                    } label: {
                        Label(localized("Reset All (100%)"), systemImage: "arrow.counterclockwise")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    processMixer.refreshProcesses()
                } label: {
                    Label(localized("Refresh"), systemImage: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Divider()

            if processMixer.activeSessions.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "speaker.wave.2.bubble")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(localized("No applications actively using audio"))
                            .font(.system(size: 13, weight: .medium))
                        Text(localized("Play music, video, or start a call in any app (Spotify, Music, Chrome, Discord, Zoom) to control its individual volume here."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.fill.quaternary)
                )
            } else {
                VStack(spacing: 8) {
                    ForEach(processMixer.activeSessions) { session in
                        appMixerRow(session)
                    }
                }
            }
        }
        .hubCard(padding: 16)
    }

    private func appMixerRow(_ session: AudioAppSession) -> some View {
        let effectivePercent = Int(round((session.isMuted ? 0 : session.volume) * 100))
        let isAtDefault = !session.isMuted && session.volume >= 0.99 && session.outputDeviceUID == nil
        let isDucked = duckingManager.isDuckingActive && duckingManager.duckedSessionIDs.contains(session.id)
        let selectedOutputName: String = {
            if let uid = session.outputDeviceUID,
               let dev = audioManager.availableOutputDevices.first(where: { $0.uid == uid }) {
                return dev.name
            }
            return localized("Default Output")
        }()

        return HStack(spacing: 12) {
            Image(nsImage: processMixer.icon(for: session))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(session.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)

                    if session.isRunningOutput {
                        StatusBadge(localized("Playing"), icon: "speaker.wave.2.fill", color: .green)
                    }

                    if session.isRunningInput {
                        StatusBadge(localized("Mic Active"), icon: "mic.fill", color: .orange)
                    }

                    if isDucked {
                        StatusBadge(localized("Ducked"), icon: "arrow.down.circle.fill", color: .teal)
                    }
                }

                Text(session.bundleID.isEmpty ? "PID \(session.pid)" : session.bundleID)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 190, alignment: .leading)

            // Per-App Output Routing Menu
            Menu {
                Button {
                    processMixer.setOutputDevice(nil, for: session.id)
                } label: {
                    HStack {
                        Image(systemName: "speaker.wave.2")
                        Text(localized("System Default"))
                        if session.outputDeviceUID == nil {
                            Image(systemName: "checkmark")
                        }
                    }
                }

                Divider()

                ForEach(audioManager.availableOutputDevices) { device in
                    Button {
                        processMixer.setOutputDevice(device.uid, for: session.id)
                    } label: {
                        HStack {
                            Image(systemName: device.iconName)
                            Text(device.name)
                            if session.outputDeviceUID == device.uid {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: session.outputDeviceUID == nil ? "arrow.triangle.branch" : "hifispeaker.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(session.outputDeviceUID == nil ? Color.secondary : Color.cyan)
                    Text(selectedOutputName)
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(session.outputDeviceUID == nil ? Color.secondary.opacity(0.08) : Color.cyan.opacity(0.14))
                )
            }
            .menuStyle(.borderlessButton)
            .frame(width: 130, alignment: .leading)
            .help(localized("Route this app to a specific audio output device"))

            Button {
                processMixer.toggleMute(for: session.id)
            } label: {
                Image(systemName: session.isMuted ? "speaker.slash.fill" : (session.volume < 0.01 ? "speaker.fill" : "speaker.wave.2.fill"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(session.isMuted ? Color.red : Color.primary)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(session.isMuted ? Color.red.opacity(0.14) : Color.secondary.opacity(0.10))
                    )
            }
            .buttonStyle(.plain)
            .help(session.isMuted ? localized("Unmute Application") : localized("Mute Application"))

            Slider(
                value: Binding(
                    get: { Double(session.isMuted ? 0 : session.volume) },
                    set: { processMixer.setVolume(Float($0), for: session.id) }
                ),
                in: 0...1
            )
            .controlSize(.small)

            Text(session.isMuted ? localized("Muted") : "\(effectivePercent)%")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(session.isMuted ? Color.red : Color.secondary)
                .frame(width: 48, alignment: .trailing)

            Button {
                processMixer.setMuted(false, for: session.id)
                processMixer.setVolume(1.0, for: session.id)
                processMixer.setOutputDevice(nil, for: session.id)
            } label: {
                Text("100%")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(isAtDefault)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.fill.quaternary)
        )
    }

    private var outputDeviceControlCard: some View {
        let preferredOutputTag = audioManager.preferredOutputUID ?? ""
        let preferredIsDisconnected = !preferredOutputTag.isEmpty
            && !audioManager.availableOutputDevices.contains(where: { $0.uid == preferredOutputTag })

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                HubIcon(systemName: "headphones", tint: .blue, size: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text(localized("Headphones & Audio Output Control"))
                        .font(.headline)
                    Text(localized("Choose your active sound output and configure your preferred default headphones or speakers."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    audioManager.refreshDevices()
                } label: {
                    Label(localized("Refresh"), systemImage: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                if !audioManager.availableOutputDevices.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(localized("Available Audio Outputs"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        VStack(spacing: 5) {
                            ForEach(audioManager.availableOutputDevices) { device in
                                let isActive = audioManager.isCurrentOutput(device)
                                let isPreferred = audioManager.isPreferredOutput(device)
                                audioDeviceRow(
                                    device: device,
                                    isActive: isActive,
                                    accentColor: .cyan,
                                    secondaryBadge: isPreferred ? (localized("Default"), nil, .blue) : nil,
                                    actionIcon: isPreferred ? "pin.fill" : "pin",
                                    actionTint: isPreferred ? .blue : .secondary,
                                    actionHighlighted: isPreferred,
                                    actionHelp: isPreferred ? localized("Remove Default") : localized("Pin as Default"),
                                    onSelect: { audioManager.selectOutputDevice(device) },
                                    onAction: { audioManager.setPreferredOutput(to: isPreferred ? nil : device) }
                                )
                            }
                        }
                    }

                    Divider()
                }

                HStack(spacing: 12) {
                    Text(localized("Default Headphones/Output:"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 150, alignment: .leading)

                    Picker("", selection: Binding(
                        get: { preferredOutputTag },
                        set: { newUID in
                            if newUID.isEmpty {
                                audioManager.setPreferredOutput(to: nil)
                            } else if let dev = audioManager.availableOutputDevices.first(where: { $0.uid == newUID }) {
                                audioManager.setPreferredOutput(to: dev)
                            }
                        }
                    )) {
                        Text(localized("System Default (No Preference)")).tag("")
                        if preferredIsDisconnected {
                            let label = audioManager.preferredOutputName ?? preferredOutputTag
                            Text("\(label) (\(localized("Disconnected")))").tag(preferredOutputTag)
                        }
                        ForEach(audioManager.availableOutputDevices) { device in
                            HStack {
                                Image(systemName: device.iconName)
                                Text(device.name)
                            }
                            .tag(device.uid)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 320)

                    if let currentOut = audioManager.currentOutputDevice {
                        Button {
                            audioManager.setPreferredOutput(to: currentOut)
                        } label: {
                            Label(localized("Set Current as Default"), systemImage: "pin.fill")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(audioManager.isPreferredOutput(currentOut))
                    }
                }

                Toggle(isOn: $audioManager.autoSwitchPreferredOutput) {
                    Text(localized("Automatically switch to default output device when connected"))
                        .font(.system(size: 12))
                }
                .toggleStyle(.checkbox)

                Toggle(isOn: $volumeManager.rememberVolumePerDevice) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(localized("Remember volume per output device"))
                            .font(.system(size: 12, weight: .medium))
                        Text(localized("Automatically save and restore master volume for each output (e.g., 35% MacBook Speakers, 60% AirPods, 80% HDMI)."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)

                Divider()

                // Stereo L/R Balance & Mono Downmix per Output
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Text(localized("Stereo Balance (L / R):"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 150, alignment: .leading)

                        Text("L")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)

                        Slider(
                            value: Binding(
                                get: { Double(eqEngine.currentBalance) },
                                set: { eqEngine.setBalance(Float($0)) }
                            ),
                            in: -1...1
                        )
                        .frame(maxWidth: 200)

                        Text("R")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)

                        Text(balanceLabel(eqEngine.currentBalance))
                            .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)

                        if !eqEngine.currentOutputConfig.isIdentity {
                            Button {
                                eqEngine.resetBalanceAndMono()
                            } label: {
                                Text(localized("Center"))
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { eqEngine.isCurrentOutputMono },
                        set: { eqEngine.setMonoDownmix($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(localized("Mono Downmix for Current Output"))
                                .font(.system(size: 12, weight: .medium))
                            Text(localized("Combines left and right channels into both ears — ideal when using a single AirPod or for accessibility."))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.fill.quaternary)
            )
        }
        .hubCard(padding: 16)
    }

    private var microphoneControlCard: some View {
        let lockedUID = audioManager.lockedMicrophoneUID ?? ""
        let pickerTag = !lockedUID.isEmpty ? lockedUID : (audioManager.currentInputDevice?.uid ?? "")
        let lockedIsDisconnected = !lockedUID.isEmpty
            && !audioManager.availableInputDevices.contains(where: { $0.uid == lockedUID })

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                HubIcon(systemName: "mic.badge.plus", tint: .green, size: 38)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(localized("Microphone Control & Persistent Default"))
                            .font(.headline)

                        if audioManager.isMicrophoneLocked {
                            StatusBadge(localized("Microphone Locked"), icon: "lock.fill", color: .green)
                        }
                    }

                    Text(localized("Set your preferred interface (e.g., Maono USB) as the permanent default microphone so AirPods never hijack your input."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    audioManager.refreshDevices()
                } label: {
                    Label(localized("Refresh"), systemImage: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(localized("Always Enforce Default Microphone When Connected"))
                            .font(.system(size: 13, weight: .semibold))
                        Text(localized("When enabled, the selected microphone immediately assumes default input whenever connected and never loses priority to Bluetooth headsets."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Toggle("", isOn: $audioManager.isMicrophoneLocked)
                        .toggleStyle(.switch)
                }

                HStack(spacing: 12) {
                    Text(localized("Default Microphone:"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 150, alignment: .leading)

                    Picker("", selection: Binding(
                        get: { pickerTag },
                        set: { newUID in
                            if let device = audioManager.availableInputDevices.first(where: { $0.uid == newUID }) {
                                audioManager.lockMicrophone(to: device)
                            }
                        }
                    )) {
                        if audioManager.availableInputDevices.isEmpty && !lockedIsDisconnected {
                            Text(localized("No microphones detected")).tag("")
                        } else {
                            if pickerTag.isEmpty {
                                Text(localized("Select Microphone")).tag("")
                            }
                            if lockedIsDisconnected {
                                let label = audioManager.lockedMicrophoneName ?? lockedUID
                                Text("\(label) (\(localized("Disconnected")))").tag(lockedUID)
                            }
                            ForEach(audioManager.availableInputDevices) { device in
                                HStack {
                                    Image(systemName: device.iconName)
                                    Text(device.name)
                                }
                                .tag(device.uid)
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 320)

                    if let current = audioManager.currentInputDevice {
                        Button {
                            audioManager.lockMicrophone(to: current)
                        } label: {
                            Label(localized("Lock Current"), systemImage: "lock.fill")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .controlSize(.small)
                        .disabled(audioManager.isMicrophoneLocked && audioManager.isLockedMicrophone(current))
                    }

                    if audioManager.isMicrophoneLocked {
                        Button {
                            audioManager.unlockMicrophone()
                        } label: {
                            Label(localized("Unlock"), systemImage: "lock.open")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                if audioManager.isMicrophoneLocked,
                   let lockedName = audioManager.lockedMicrophoneName,
                   !audioManager.availableInputDevices.contains(where: { audioManager.isLockedMicrophone($0) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.orange)
                        Text(String(format: localized("Fixed microphone “%@” is currently unplugged. As soon as it is connected, MonoHub will automatically make it the default input."), lockedName))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !audioManager.availableInputDevices.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(localized("Available Microphones"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        VStack(spacing: 5) {
                            ForEach(audioManager.availableInputDevices) { device in
                                let isActive = audioManager.isCurrentInput(device)
                                let isLocked = audioManager.isLockedMicrophone(device)
                                audioDeviceRow(
                                    device: device,
                                    isActive: isActive,
                                    accentColor: .green,
                                    secondaryBadge: isLocked ? (localized("Locked Default"), "lock.fill", .green) : nil,
                                    actionIcon: isLocked ? "lock.fill" : "lock.open",
                                    actionTint: isLocked ? .green : .secondary,
                                    actionHighlighted: isLocked,
                                    actionHelp: isLocked ? localized("Unlock Microphone") : localized("Lock This Microphone"),
                                    onSelect: { audioManager.selectInputDevice(device, updateLockIfLocked: true) },
                                    onAction: { audioManager.toggleMicrophoneLock(for: device) }
                                )
                            }
                        }
                    }
                }

                Toggle(isOn: $audioManager.autoProtectMicrophoneOnBluetooth) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(localized("Prevent AirPods / Bluetooth from Hijacking Microphone"))
                            .font(.system(size: 12, weight: .medium))
                        Text(localized("Even if no specific microphone is locked, MonoHub prevents Bluetooth headphones from stealing the active microphone from your USB or Mac microphone."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)

                Divider()

                HStack(spacing: 14) {
                    Text(localized("Input Gain & Level:"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 150, alignment: .leading)

                    Button {
                        audioManager.toggleInputMute()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: audioManager.isInputMuted ? "mic.slash.fill" : "mic.fill")
                            Text(audioManager.isInputMuted ? localized("Muted") : localized("Active"))
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(audioManager.isInputMuted ? Color.red : Color.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill((audioManager.isInputMuted ? Color.red : Color.green).opacity(0.14))
                        )
                    }
                    .buttonStyle(.plain)

                    Slider(
                        value: Binding(
                            get: { Double(audioManager.isInputMuted ? 0 : audioManager.inputVolume) },
                            set: { audioManager.setInputVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .frame(maxWidth: 220)

                    Text("\(Int(round((audioManager.isInputMuted ? 0 : audioManager.inputVolume) * 100)))%")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .frame(width: 42, alignment: .trailing)

                    HStack(spacing: 6) {
                        Button {
                            notchPrefs.musicEnableMicLevelMeter.toggle()
                            audioManager.syncMeteringState()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: notchPrefs.musicEnableMicLevelMeter ? "waveform.circle.fill" : "waveform.circle")
                                    .font(.system(size: 11))
                                Text(localized("Signal:"))
                                    .font(.caption2)
                            }
                            .foregroundStyle(notchPrefs.musicEnableMicLevelMeter ? Color.green : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(localized("Live microphone level meter (VU meter)"))

                        if notchPrefs.musicEnableMicLevelMeter {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.secondary.opacity(0.18))
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [.green, .yellow, .orange],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: max(3, geo.size.width * CGFloat(min(1.0, max(0.0, audioManager.micLevel)))))
                                        .animation(.linear(duration: 0.08), value: audioManager.micLevel)
                                }
                            }
                            .frame(width: 80, height: 7)
                        }
                    }
                }

                HStack(spacing: 12) {
                    Text(localized("Microphone Mode:"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 150, alignment: .leading)

                    StatusBadge(audioManager.currentMicrophoneModeTitle, color: .purple)

                    Button {
                        audioManager.showVoiceIsolationPicker()
                    } label: {
                        Label(localized("Change Voice Isolation Mode…"), systemImage: "waveform.badge.mic")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.fill.quaternary)
            )
        }
        .hubCard(padding: 16)
    }

    private func audioDeviceRow(
        device: AudioDeviceInfo,
        isActive: Bool,
        accentColor: Color,
        secondaryBadge: (title: String, icon: String?, color: Color)?,
        actionIcon: String,
        actionTint: Color,
        actionHighlighted: Bool,
        actionHelp: String,
        onSelect: @escaping () -> Void,
        onAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Image(systemName: device.iconName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(isActive ? accentColor : Color.secondary)
                        .frame(width: 22)

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 6) {
                            Text(device.name)
                                .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if isActive {
                                StatusBadge(localized("Active"), color: accentColor)
                            }

                            if let badge = secondaryBadge {
                                StatusBadge(badge.title, icon: badge.icon, color: badge.color)
                            }
                        }

                        Text(device.transportType.localizedLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onAction) {
                Image(systemName: actionIcon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(actionTint)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(actionHighlighted ? actionTint.opacity(0.14) : Color.secondary.opacity(0.08))
                    )
            }
            .buttonStyle(.plain)
            .help(actionHelp)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isActive ? accentColor.opacity(0.09) : Color.clear)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(.background.secondary.opacity(isActive ? 0.45 : 0.7))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isActive ? accentColor.opacity(0.35) : Color.secondary.opacity(0.14), lineWidth: 1)
        )
    }

    private func balanceLabel(_ balance: Float) -> String {
        if abs(balance) < 0.025 {
            return localized("Center")
        }
        let pct = Int(round(abs(balance) * 100))
        return balance < 0 ? "L \(pct)%" : "R \(pct)%"
    }
}
