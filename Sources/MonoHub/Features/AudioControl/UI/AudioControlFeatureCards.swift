import SwiftUI
import AppKit

/// Modular cards for the advanced Sound & Audio Control features:
/// - 10-band vDSP Equalizer & Presets
/// - Stereo L/R Balance & Mono Downmix
/// - Smart Auto-Ducking in Calls
/// - Automatic Audio Profiles by Context / App
/// - Global Push-to-Talk / Push-to-Mute + Notch Indicator
/// - 1-Click Simultaneous Output (Multi-Output / Audio Sharing)
struct AudioEqualizerCard: View {
    @Bindable private var eqEngine = AudioEqualizerEngine.shared
    @State private var showBandSliders = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                HubIcon(systemName: "waveform.path.ecg", tint: .purple, size: 38)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(localized("Parametric Equalizer & Presets"))
                            .font(.headline)
                        if eqEngine.isEQEnabled && eqEngine.selectedPreset != .flat {
                            StatusBadge(eqEngine.selectedPreset.localizedTitle, color: .purple)
                        }
                    }
                    Text(localized("Lightweight 10-band vDSP equalizer and quick audio presets (Voice/Podcast, Bass Boost, Late Night Compressor)."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: $eqEngine.isEQEnabled)
                    .toggleStyle(.switch)
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                // Quick Presets Row
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AudioEQPreset.allCases) { preset in
                            let isSelected = eqEngine.selectedPreset == preset && (eqEngine.isEQEnabled || preset == .flat)
                            Button {
                                eqEngine.selectPreset(preset)
                                if preset == .custom {
                                    showBandSliders = true
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: preset.iconName)
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(preset.localizedTitle)
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? Color.purple.opacity(0.22) : Color.secondary.opacity(0.10))
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(isSelected ? Color.purple.opacity(0.6) : Color.clear, lineWidth: 1)
                                )
                                .foregroundStyle(isSelected ? Color.purple : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 12) {
                    Toggle(isOn: $eqEngine.enableGlobalDSPTap) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(localized("Apply EQ Globally to All System Audio"))
                                .font(.system(size: 12, weight: .medium))
                            Text(localized("When off, EQ runs with zero overhead on apps already tapped by the Per-App Mixer."))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)

                    Spacer()

                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            showBandSliders.toggle()
                        }
                    } label: {
                        Label(
                            showBandSliders ? localized("Hide 10-Band EQ") : localized("10-Band EQ"),
                            systemImage: showBandSliders ? "chevron.up" : "slider.vertical.3"
                        )
                        .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if eqEngine.isEQEnabled {
                        Button {
                            eqEngine.resetEQ()
                        } label: {
                            Text(localized("Reset"))
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                if showBandSliders {
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(0..<10, id: \.self) { idx in
                            VStack(spacing: 4) {
                                Text(String(format: "%+.0f", eqEngine.bandGainsDB[idx]))
                                    .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(abs(eqEngine.bandGainsDB[idx]) > 0.1 ? Color.purple : Color.secondary)

                                Slider(
                                    value: Binding(
                                        get: { Double(eqEngine.bandGainsDB[idx]) },
                                        set: { eqEngine.setBandGain(Float($0), at: idx) }
                                    ),
                                    in: -12...12
                                )
                                .controlSize(.mini)
                                .rotationEffect(.degrees(-90))
                                .frame(width: 24, height: 82)

                                Text(AudioBiquadDSPProcessor.bandLabels[idx])
                                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.secondary.opacity(0.06))
                    )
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
}

struct AudioAutoDuckingCard: View {
    @Bindable private var ducking = AudioAutoDuckingManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                HubIcon(systemName: "waveform.and.mic", tint: .teal, size: 38)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(localized("Smart Auto-Ducking in Calls"))
                            .font(.headline)
                        if ducking.isDuckingActive {
                            StatusBadge(localized("Ducking Active"), icon: "arrow.down.circle.fill", color: .teal)
                        }
                    }
                    Text(localized("Automatically lowers media apps (Music, Spotify, YouTube) when another app activates the microphone and smoothly restores volume afterwards."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: $ducking.isEnabled)
                    .toggleStyle(.switch)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(localized("Ducking Target Volume:"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 160, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { Double(ducking.duckingLevel) },
                            set: { ducking.duckingLevel = Float($0) }
                        ),
                        in: 0.05...0.75,
                        step: 0.05
                    )
                    .frame(maxWidth: 220)

                    Text("\(Int(round(ducking.duckingLevel * 100)))%")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .frame(width: 42, alignment: .trailing)
                }

                HStack(spacing: 12) {
                    Text(localized("Restore Delay:"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 160, alignment: .leading)

                    Slider(
                        value: $ducking.releaseDelaySeconds,
                        in: 0.0...4.0,
                        step: 0.2
                    )
                    .frame(maxWidth: 220)

                    Text(String(format: "%.1fs", ducking.releaseDelaySeconds))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .frame(width: 42, alignment: .trailing)
                }

                if ducking.isDuckingActive, !ducking.triggeringAppNames.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.teal)
                        Text(String(format: localized("Triggered by: %@"), ducking.triggeringAppNames.joined(separator: ", ")))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.fill.quaternary)
            )
            .opacity(ducking.isEnabled ? 1.0 : 0.65)
        }
        .hubCard(padding: 16)
    }
}

struct AudioProfilesCard: View {
    @Bindable private var profileManager = AudioProfileManager.shared
    private let audioManager = AudioDeviceManager.shared
    @State private var editingProfile: AudioProfile?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                HubIcon(systemName: "person.2.wave.2.fill", tint: .indigo, size: 38)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(localized("Automatic Audio Profiles"))
                            .font(.headline)
                        if let active = profileManager.activeProfile {
                            StatusBadge(active.name, icon: active.iconName, color: .indigo)
                        }
                    }
                    Text(localized("Automatically switch output, microphone lock, voice mode, EQ, and media volume when specific apps open or enter a call."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    editingProfile = AudioProfile(name: localized("New Profile"), isEnabled: true)
                } label: {
                    Label(localized("Add Profile"), systemImage: "plus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Toggle("", isOn: $profileManager.isAutoSwitchingEnabled)
                    .toggleStyle(.switch)
            }

            Divider()

            VStack(spacing: 8) {
                ForEach(profileManager.profiles) { profile in
                    let isActive = profileManager.activeProfileID == profile.id
                    HStack(spacing: 10) {
                        Image(systemName: profile.iconName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(isActive ? Color.indigo : Color.secondary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(profile.name)
                                    .font(.system(size: 13, weight: .semibold))
                                if isActive {
                                    StatusBadge(localized("Active"), color: .indigo)
                                }
                                if profile.lockMicrophone {
                                    StatusBadge(localized("Lock Mic"), icon: "lock.fill", color: .green)
                                }
                                if let mediaVol = profile.mediaAppsVolume {
                                    StatusBadge("\(localized("Media")) \(Int(round(mediaVol * 100)))%", color: .orange)
                                }
                                if let preset = profile.eqPreset, preset != .flat {
                                    StatusBadge(preset.localizedTitle, color: .purple)
                                }
                            }

                            Text(profileSummary(profile))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        Toggle(localized("Auto"), isOn: Binding(
                            get: { profile.isEnabled },
                            set: { profileManager.setProfileEnabled($0, id: profile.id) }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.caption)

                        Button {
                            if isActive {
                                profileManager.deactivateCurrentProfile()
                            } else {
                                profileManager.activateProfile(profile, autoTriggered: false)
                            }
                        } label: {
                            Text(isActive ? localized("Deactivate") : localized("Activate"))
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            editingProfile = profile
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 11.5))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help(localized("Edit Profile"))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isActive ? Color.indigo.opacity(0.10) : Color.secondary.opacity(0.06))
                    )
                }
            }
        }
        .hubCard(padding: 16)
        .sheet(item: $editingProfile) { profile in
            AudioProfileEditorSheet(
                profile: profile,
                isNew: !profileManager.profiles.contains(where: { $0.id == profile.id }),
                onSave: { updated in
                    if profileManager.profiles.contains(where: { $0.id == updated.id }) {
                        profileManager.updateProfile(updated)
                    } else {
                        profileManager.addProfile(updated)
                    }
                },
                onDelete: {
                    profileManager.deleteProfile(id: profile.id)
                }
            )
        }
    }

    private func profileSummary(_ profile: AudioProfile) -> String {
        var parts: [String] = []
        if !profile.triggerBundleIDs.isEmpty {
            let count = profile.triggerBundleIDs.count
            parts.append(String(format: localized("%d trigger apps"), count))
        }
        if let outUID = profile.outputDeviceUID,
           let dev = audioManager.availableOutputDevices.first(where: { $0.uid == outUID }) {
            parts.append("\(localized("Output")): \(dev.name)")
        }
        if let inUID = profile.inputDeviceUID,
           let dev = audioManager.availableInputDevices.first(where: { $0.uid == inUID }) {
            parts.append("\(localized("Mic")): \(dev.name)")
        }
        if profile.microphoneMode != .unchanged {
            parts.append(profile.microphoneMode.localizedTitle)
        }
        return parts.isEmpty ? localized("Manual profile") : parts.joined(separator: " · ")
    }
}

private struct AudioProfileEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let audioManager = AudioDeviceManager.shared

    @State var profile: AudioProfile
    let isNew: Bool
    let onSave: (AudioProfile) -> Void
    let onDelete: () -> Void

    @State private var triggerAppsText: String = ""
    @State private var limitMediaVolume: Bool = false
    @State private var mediaVolumeValue: Double = 0.20

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? localized("New Audio Profile") : localized("Edit Audio Profile"))
                .font(.headline)

            Form {
                TextField(localized("Profile Name"), text: $profile.name)

                TextField(localized("Trigger Bundle IDs (comma-separated)"), text: $triggerAppsText)

                Toggle(localized("Only trigger when app activates microphone"), isOn: $profile.triggerOnlyWhenMicActive)

                Picker(localized("Output Device"), selection: Binding(
                    get: { profile.outputDeviceUID ?? "" },
                    set: { profile.outputDeviceUID = $0.isEmpty ? nil : $0 }
                )) {
                    Text(localized("Keep Current")).tag("")
                    ForEach(audioManager.availableOutputDevices) { dev in
                        Text(dev.name).tag(dev.uid)
                    }
                }

                Picker(localized("Microphone"), selection: Binding(
                    get: { profile.inputDeviceUID ?? "" },
                    set: { profile.inputDeviceUID = $0.isEmpty ? nil : $0 }
                )) {
                    Text(localized("Keep Current")).tag("")
                    ForEach(audioManager.availableInputDevices) { dev in
                        Text(dev.name).tag(dev.uid)
                    }
                }

                Toggle(localized("Lock Microphone while active"), isOn: $profile.lockMicrophone)

                Picker(localized("EQ Preset"), selection: Binding(
                    get: { profile.eqPreset?.rawValue ?? "" },
                    set: { profile.eqPreset = AudioEQPreset(rawValue: $0) }
                )) {
                    Text(localized("Keep Current")).tag("")
                    ForEach(AudioEQPreset.allCases.filter { $0 != .custom }) { preset in
                        Text(preset.localizedTitle).tag(preset.rawValue)
                    }
                }

                Toggle(localized("Reduce Media Apps Volume"), isOn: $limitMediaVolume)
                if limitMediaVolume {
                    HStack {
                        Slider(value: $mediaVolumeValue, in: 0.05...0.80, step: 0.05)
                        Text("\(Int(round(mediaVolumeValue * 100)))%")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                if !isNew {
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: {
                        Text(localized("Delete"))
                    }
                }
                Spacer()
                Button(localized("Cancel")) {
                    dismiss()
                }
                Button(localized("Save")) {
                    profile.triggerBundleIDs = triggerAppsText
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    profile.mediaAppsVolume = limitMediaVolume ? Float(mediaVolumeValue) : nil
                    onSave(profile)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 460)
        .onAppear {
            triggerAppsText = profile.triggerBundleIDs.joined(separator: ", ")
            if let vol = profile.mediaAppsVolume {
                limitMediaVolume = true
                mediaVolumeValue = Double(vol)
            }
        }
    }
}

struct PushToTalkCard: View {
    @Bindable private var ptt = PushToTalkManager.shared
    private let audioManager = AudioDeviceManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                HubIcon(
                    systemName: audioManager.isInputMuted ? "mic.slash.circle.fill" : "mic.circle.fill",
                    tint: audioManager.isInputMuted ? .red : .green,
                    size: 38
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(localized("Push-to-Talk / Push-to-Mute & Notch Indicator"))
                            .font(.headline)
                        if ptt.mode != .off {
                            StatusBadge(ptt.shortcutPreset.displayLabel, color: .green)
                        }
                    }
                    Text(localized("Configure a global shortcut to hold-to-talk, hold-to-mute, or double-tap toggle with instant Notch feedback."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(localized("Shortcut Mode:"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 150, alignment: .leading)

                    Picker("", selection: $ptt.mode) {
                        ForEach(PushToTalkMode.allCases) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 280)
                }

                HStack(spacing: 12) {
                    Text(localized("Global Shortcut:"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 150, alignment: .leading)

                    Picker("", selection: $ptt.shortcutPreset) {
                        ForEach(PushToTalkShortcutPreset.allCases) { preset in
                            Text(preset.displayLabel).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 160)
                    .disabled(ptt.mode == .off)
                }

                Toggle(isOn: $ptt.showPersistentNotchIndicator) {
                    Text(localized("Show persistent LIVE / MUTED indicator in Dynamic Notch"))
                        .font(.system(size: 12))
                }
                .toggleStyle(.checkbox)
                .disabled(ptt.mode == .off)

                Toggle(isOn: $ptt.playFeedbackSound) {
                    Text(localized("Play subtle confirmation sound on mute/unmute"))
                        .font(.system(size: 12))
                }
                .toggleStyle(.checkbox)
                .disabled(ptt.mode == .off)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.fill.quaternary)
            )
        }
        .hubCard(padding: 16)
    }
}

struct MultiOutputSharingCard: View {
    @Bindable private var multiOutput = MultiOutputManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                HubIcon(systemName: "shareplay", tint: .pink, size: 38)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(localized("Simultaneous Output (Audio Sharing)"))
                            .font(.headline)
                        if multiOutput.isActive {
                            StatusBadge(localized("Sharing Active"), icon: "waveform", color: .pink)
                        }
                    }
                    Text(localized("Create a temporary Multi-Output device in 1 click to play audio on two headphones or speakers at once with independent volumes."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if multiOutput.isActive {
                    Button {
                        multiOutput.stopMultiOutput(restorePreviousOutput: true)
                    } label: {
                        Label(localized("Stop Sharing"), systemImage: "stop.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                } else {
                    Button {
                        multiOutput.startMultiOutput()
                    } label: {
                        Label(localized("Start Multi-Output"), systemImage: "play.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.pink)
                    .controlSize(.small)
                    .disabled(!multiOutput.canStart)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                if multiOutput.isActive {
                    VStack(spacing: 8) {
                        ForEach(multiOutput.activeSubDevices) { sub in
                            HStack(spacing: 10) {
                                Image(systemName: sub.device.iconName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.pink)
                                    .frame(width: 22)

                                Text(sub.device.name)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                    .frame(width: 180, alignment: .leading)

                                Button {
                                    multiOutput.toggleSubDeviceMute(for: sub.id)
                                } label: {
                                    Image(systemName: sub.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(sub.isMuted ? Color.red : Color.primary)
                                        .frame(width: 22, height: 22)
                                }
                                .buttonStyle(.plain)

                                Slider(
                                    value: Binding(
                                        get: { Double(sub.isMuted ? 0 : sub.volume) },
                                        set: { multiOutput.setSubDeviceVolume(Float($0), for: sub.id) }
                                    ),
                                    in: 0...1
                                )
                                .controlSize(.small)

                                Text("\(Int(round((sub.isMuted ? 0 : sub.volume) * 100)))%")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 38, alignment: .trailing)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.pink.opacity(0.08))
                            )
                        }
                    }
                } else {
                    Text(localized("Select 2 or more output devices:"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    if multiOutput.eligibleOutputDevices.count < 2 {
                        Text(localized("Connect at least 2 audio output devices (e.g., Headphones + Speakers) to enable Audio Sharing."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(multiOutput.eligibleOutputDevices) { device in
                                Toggle(isOn: Binding(
                                    get: { multiOutput.selectedDeviceUIDs.contains(device.uid) },
                                    set: { _ in multiOutput.toggleDeviceSelection(device.uid) }
                                )) {
                                    HStack(spacing: 6) {
                                        Image(systemName: device.iconName)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                        Text(device.name)
                                            .font(.system(size: 12.5))
                                    }
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                }

                if let error = multiOutput.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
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
}
