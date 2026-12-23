import Accelerate
import AppKit
import CoreAudio
import Foundation
import Observation
import Synchronization

nonisolated public enum AudioEQPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case flat
    case voicePodcast
    case bassBoost
    case lateNight
    case trebleClarity
    case custom

    public var id: String { rawValue }

    var localizedTitle: String {
        MainActor.assumeIsolated {
            switch self {
            case .flat: return localized("Flat")
            case .voicePodcast: return localized("Voice / Podcast")
            case .bassBoost: return localized("Bass Boost")
            case .lateNight: return localized("Late Night / Compressor")
            case .trebleClarity: return localized("Treble Clarity")
            case .custom: return localized("Custom")
            }
        }
    }

    var iconName: String {
        switch self {
        case .flat: return "line.3.horizontal"
        case .voicePodcast: return "waveform.badge.mic"
        case .bassBoost: return "speaker.wave.3.fill"
        case .lateNight: return "moon.stars.fill"
        case .trebleClarity: return "sparkles"
        case .custom: return "slider.vertical.3"
        }
    }

    /// 10-band ISO gains in dB: [32, 64, 125, 250, 500, 1k, 2k, 4k, 8k, 16k] Hz.
    public var defaultBandGainsDB: [Float] {
        switch self {
        case .flat:
            return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .voicePodcast:
            return [-6, -4, -2, 0, 2, 4, 4.5, 3, 1, -2]
        case .bassBoost:
            return [6, 5.5, 3.5, 1.5, 0, 0, 0, 0.5, 1, 1]
        case .lateNight:
            return [-3, -2, 0, 1.5, 2.5, 3, 2.5, 1.5, 0, -2]
        case .trebleClarity:
            return [-1, 0, 0, 0, 0.5, 1.5, 3, 4.5, 5, 4]
        case .custom:
            return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        }
    }

    public var enablesCompressor: Bool {
        self == .lateNight
    }
}

public struct AudioOutputDSPConfig: Equatable, Codable, Sendable {
    /// -1.0 = full left, 0.0 = center, +1.0 = full right.
    public var balance: Float = 0.0
    public var isMonoDownmix: Bool = false

    public init(balance: Float = 0.0, isMonoDownmix: Bool = false) {
        self.balance = max(-1.0, min(1.0, balance))
        self.isMonoDownmix = isMonoDownmix
    }

    public var isIdentity: Bool {
        abs(balance) < 0.005 && !isMonoDownmix
    }
}

/// Immutable DSP snapshot read lock-free / with try-lock by real-time audio callbacks.
nonisolated struct AudioDSPSnapshot: Equatable, Sendable {
    var preset: AudioEQPreset = .flat
    var bandGainsDB: [Float] = AudioEQPreset.flat.defaultBandGainsDB
    var compressorEnabled: Bool = false
    var balance: Float = 0.0
    var isMonoDownmix: Bool = false

    var isEQActive: Bool {
        compressorEnabled || bandGainsDB.contains { abs($0) > 0.05 }
    }

    var isBalanceOrMonoActive: Bool {
        isMonoDownmix || abs(balance) > 0.005
    }

    var needsDSPProcessing: Bool {
        isEQActive || isBalanceOrMonoActive
    }
}

/// Real-time safe vDSP 10-band peaking biquad EQ + soft-knee Late Night compressor + L/R Balance + Mono Downmix.
/// Designed to run inside CoreAudio IOProc callbacks without heap allocations on the hot path.
nonisolated final class AudioBiquadDSPProcessor: @unchecked Sendable {
    static let bandFrequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandLabels: [String] = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    static let defaultQ: Double = 1.414

    private let lock = Mutex<AudioDSPSnapshot>(AudioDSPSnapshot())
    private var appliedSnapshot = AudioDSPSnapshot()
    private var sampleRate: Double

    private var biquadSetup: vDSP_biquad_Setup?
    private var delayLeft: [Float] = Array(repeating: 0, count: 22)
    private var delayRight: [Float] = Array(repeating: 0, count: 22)
    private var scratchLeft: [Float] = Array(repeating: 0, count: 4096)
    private var scratchRight: [Float] = Array(repeating: 0, count: 4096)
    private var compressorEnvelope: Float = 0.0

    init(sampleRate: Double = 48_000) {
        self.sampleRate = max(8_000, sampleRate)
    }

    deinit {
        if let setup = biquadSetup {
            vDSP_biquad_DestroySetup(setup)
        }
    }

    func update(snapshot: AudioDSPSnapshot) {
        lock.withLock { $0 = snapshot }
    }

    func updateSampleRate(_ newRate: Double) {
        let clamped = max(8_000, newRate)
        guard abs(clamped - sampleRate) > 1.0 else { return }
        sampleRate = clamped
        rebuildBiquadIfNeeded(for: appliedSnapshot, force: true)
    }

    /// Computes normalized biquad coefficients [b0, b1, b2, a1, a2] per section for `vDSP_biquad_CreateSetup`.
    static func biquadCoefficients(gainsDB: [Float], sampleRate: Double) -> [Double] {
        var coeffs: [Double] = []
        coeffs.reserveCapacity(bandFrequencies.count * 5)
        let nyquist = sampleRate * 0.49
        for idx in 0..<bandFrequencies.count {
            let gainDB = Double(idx < gainsDB.count ? gainsDB[idx] : 0)
            let freq = min(bandFrequencies[idx], nyquist)
            if abs(gainDB) < 0.01 {
                // Pass-through identity section
                coeffs.append(contentsOf: [1.0, 0.0, 0.0, 0.0, 0.0])
                continue
            }
            let A = pow(10.0, gainDB / 40.0)
            let omega = 2.0 * Double.pi * freq / sampleRate
            let sinW = sin(omega)
            let cosW = cos(omega)
            let alpha = sinW / (2.0 * defaultQ)

            let b0 = 1.0 + alpha * A
            let b1 = -2.0 * cosW
            let b2 = 1.0 - alpha * A
            let a0 = 1.0 + alpha / A
            let a1 = -2.0 * cosW
            let a2 = 1.0 - alpha / A

            coeffs.append(b0 / a0)
            coeffs.append(b1 / a0)
            coeffs.append(b2 / a0)
            coeffs.append(a1 / a0)
            coeffs.append(a2 / a0)
        }
        return coeffs
    }

    /// Computes L/R linear gain multipliers for a stereo balance value in `-1.0 ... 1.0`.
    static func balanceGains(for balance: Float) -> (left: Float, right: Float) {
        let b = max(-1.0, min(1.0, balance))
        if b < 0 {
            return (1.0, 1.0 + b)
        } else if b > 0 {
            return (1.0 - b, 1.0)
        }
        return (1.0, 1.0)
    }

    /// Processes planar stereo buffers in-place (left and right float pointers of `frameCount` samples).
    func processStereoPlanar(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frameCount: Int
    ) {
        guard frameCount > 0 else { return }
        syncSnapshotFromLock()

        guard appliedSnapshot.needsDSPProcessing else { return }

        if appliedSnapshot.isEQActive {
            ensureScratchCapacity(frameCount)
            if let setup = biquadSetup {
                scratchLeft.withUnsafeMutableBufferPointer { scratchL in
                    scratchRight.withUnsafeMutableBufferPointer { scratchR in
                        guard let dstL = scratchL.baseAddress, let dstR = scratchR.baseAddress else { return }
                        vDSP_biquad(setup, &delayLeft, left, 1, dstL, 1, vDSP_Length(frameCount))
                        vDSP_biquad(setup, &delayRight, right, 1, dstR, 1, vDSP_Length(frameCount))
                        memcpy(left, dstL, frameCount * MemoryLayout<Float>.size)
                        memcpy(right, dstR, frameCount * MemoryLayout<Float>.size)
                    }
                }
            }
            if appliedSnapshot.compressorEnabled {
                applyLateNightCompressor(left: left, right: right, frameCount: frameCount)
            }
        }

        if appliedSnapshot.isMonoDownmix {
            var half: Float = 0.5
            // left = (left + right) * 0.5; right = left
            vDSP_vadd(left, 1, right, 1, left, 1, vDSP_Length(frameCount))
            vDSP_vsmul(left, 1, &half, left, 1, vDSP_Length(frameCount))
            memcpy(right, left, frameCount * MemoryLayout<Float>.size)
        }

        if abs(appliedSnapshot.balance) > 0.005 {
            var (gainL, gainR) = Self.balanceGains(for: appliedSnapshot.balance)
            if abs(gainL - 1.0) > 0.001 {
                vDSP_vsmul(left, 1, &gainL, left, 1, vDSP_Length(frameCount))
            }
            if abs(gainR - 1.0) > 0.001 {
                vDSP_vsmul(right, 1, &gainR, right, 1, vDSP_Length(frameCount))
            }
        }
    }

    /// Processes an interleaved stereo buffer in-place (`frameCount` stereo frames = `frameCount * 2` floats).
    func processStereoInterleaved(_ buffer: UnsafeMutablePointer<Float>, frameCount: Int) {
        guard frameCount > 0 else { return }
        syncSnapshotFromLock()
        guard appliedSnapshot.needsDSPProcessing else { return }

        ensureScratchCapacity(frameCount)
        scratchLeft.withUnsafeMutableBufferPointer { bufL in
            scratchRight.withUnsafeMutableBufferPointer { bufR in
                guard let ptrL = bufL.baseAddress, let ptrR = bufR.baseAddress else { return }
                // Deinterleave
                var zero: Float = 0
                vDSP_vsadd(buffer, 2, &zero, ptrL, 1, vDSP_Length(frameCount))
                vDSP_vsadd(buffer.advanced(by: 1), 2, &zero, ptrR, 1, vDSP_Length(frameCount))

                // Process EQ / Compressor / Mono / Balance
                if appliedSnapshot.isEQActive, let setup = biquadSetup {
                    vDSP_biquad(setup, &delayLeft, ptrL, 1, ptrL, 1, vDSP_Length(frameCount))
                    vDSP_biquad(setup, &delayRight, ptrR, 1, ptrR, 1, vDSP_Length(frameCount))
                }
                if appliedSnapshot.compressorEnabled {
                    applyLateNightCompressor(left: ptrL, right: ptrR, frameCount: frameCount)
                }
                if appliedSnapshot.isMonoDownmix {
                    var half: Float = 0.5
                    vDSP_vadd(ptrL, 1, ptrR, 1, ptrL, 1, vDSP_Length(frameCount))
                    vDSP_vsmul(ptrL, 1, &half, ptrL, 1, vDSP_Length(frameCount))
                    memcpy(ptrR, ptrL, frameCount * MemoryLayout<Float>.size)
                }
                if abs(appliedSnapshot.balance) > 0.005 {
                    var (gainL, gainR) = Self.balanceGains(for: appliedSnapshot.balance)
                    if abs(gainL - 1.0) > 0.001 {
                        vDSP_vsmul(ptrL, 1, &gainL, ptrL, 1, vDSP_Length(frameCount))
                    }
                    if abs(gainR - 1.0) > 0.001 {
                        vDSP_vsmul(ptrR, 1, &gainR, ptrR, 1, vDSP_Length(frameCount))
                    }
                }

                // Re-interleave
                vDSP_vsadd(ptrL, 1, &zero, buffer, 2, vDSP_Length(frameCount))
                vDSP_vsadd(ptrR, 1, &zero, buffer.advanced(by: 1), 2, vDSP_Length(frameCount))
            }
        }
    }

    private func syncSnapshotFromLock() {
        let next = lock.withLock { $0 }
        guard next != appliedSnapshot else { return }
        let gainsChanged = next.bandGainsDB != appliedSnapshot.bandGainsDB
        appliedSnapshot = next
        if gainsChanged {
            rebuildBiquadIfNeeded(for: next, force: false)
        }
    }

    private func rebuildBiquadIfNeeded(for snapshot: AudioDSPSnapshot, force: Bool) {
        guard force || snapshot.bandGainsDB.contains(where: { abs($0) > 0.05 }) else {
            if let setup = biquadSetup {
                vDSP_biquad_DestroySetup(setup)
                biquadSetup = nil
            }
            return
        }
        let coeffs = Self.biquadCoefficients(gainsDB: snapshot.bandGainsDB, sampleRate: sampleRate)
        let newSetup = vDSP_biquad_CreateSetup(coeffs, vDSP_Length(Self.bandFrequencies.count))
        if let old = biquadSetup {
            vDSP_biquad_DestroySetup(old)
        }
        biquadSetup = newSetup
        for i in 0..<delayLeft.count {
            delayLeft[i] = 0
            delayRight[i] = 0
        }
    }

    private func ensureScratchCapacity(_ frameCount: Int) {
        if scratchLeft.count < frameCount {
            scratchLeft = Array(repeating: 0, count: frameCount)
            scratchRight = Array(repeating: 0, count: frameCount)
        }
    }

    /// Lightweight soft-knee dynamic compressor for Late Night listening.
    /// Boosts quiet dialogue gently (+3 dB makeup) while compressing peaks above -16 dBFS (ratio 3.5:1).
    private func applyLateNightCompressor(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frameCount: Int
    ) {
        let threshold: Float = 0.16 // ~ -16 dBFS
        let ratio: Float = 3.5
        let makeupGain: Float = 1.35
        let attackCoeff: Float = 0.08
        let releaseCoeff: Float = 0.0025
        var env = compressorEnvelope

        for i in 0..<frameCount {
            let peak = max(abs(left[i]), abs(right[i]))
            if peak > env {
                env += attackCoeff * (peak - env)
            } else {
                env += releaseCoeff * (peak - env)
            }

            var gain = makeupGain
            if env > threshold {
                let over = env / threshold
                let compressed = powf(over, 1.0 / ratio - 1.0)
                gain = makeupGain * compressed
            }

            // Soft clip ceiling at ±0.98
            let outL = max(-0.98, min(0.98, left[i] * gain))
            let outR = max(-0.98, min(0.98, right[i] * gain))
            left[i] = outL
            right[i] = outR
        }
        compressorEnvelope = env
    }
}

/// Optional global output tap for applying EQ / Mono Downmix / Stereo Balance across all system audio.
nonisolated final class GlobalAudioDSPTap: @unchecked Sendable {
    let dspProcessor = AudioBiquadDSPProcessor()
    private(set) var tapObjectID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private(set) var aggregateDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private(set) var currentOutputDeviceUID: String?
    private var ioProcID: AudioDeviceIOProcID?

    func configure(snapshot: AudioDSPSnapshot, outputDeviceUID: String?, excludeProcessIDs: [AudioObjectID]) -> Bool {
        dspProcessor.update(snapshot: snapshot)

        guard snapshot.needsDSPProcessing, let outUID = outputDeviceUID, !outUID.isEmpty else {
            teardown()
            return true
        }

        if aggregateDeviceID != kAudioObjectUnknown && currentOutputDeviceUID == outUID {
            return true
        }

        teardown()
        return createGlobalTap(outputDeviceUID: outUID, excludeProcessIDs: excludeProcessIDs)
    }

    private func createGlobalTap(outputDeviceUID outUID: String, excludeProcessIDs: [AudioObjectID]) -> Bool {
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: excludeProcessIDs)
        let tapUUID = UUID()
        desc.uuid = tapUUID
        desc.name = "MonoHub Global EQ Tap"
        desc.isPrivate = true
        desc.muteBehavior = .mutedWhenTapped

        var newTapID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(desc, &newTapID)
        guard tapStatus == noErr, newTapID != kAudioObjectUnknown else {
            return false
        }
        self.tapObjectID = newTapID

        let aggUID = "com.monohub.globaldsp.\(UUID().uuidString)"
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "MonoHub Audio DSP",
            kAudioAggregateDeviceUIDKey as String: aggUID,
            kAudioAggregateDeviceMainSubDeviceKey as String: outUID,
            kAudioAggregateDeviceIsPrivateKey as String: true,
            kAudioAggregateDeviceIsStackedKey as String: false,
            kAudioAggregateDeviceTapAutoStartKey as String: true,
            kAudioAggregateDeviceSubDeviceListKey as String: [
                [
                    kAudioSubDeviceUIDKey as String: outUID,
                    kAudioSubDeviceInputChannelsKey as String: 0,
                    kAudioSubDeviceDriftCompensationKey as String: false
                ]
            ],
            kAudioAggregateDeviceTapListKey as String: [
                [
                    kAudioSubTapUIDKey as String: tapUUID.uuidString,
                    kAudioSubTapDriftCompensationKey as String: true
                ]
            ]
        ]

        var newAggID = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &newAggID)
        guard aggStatus == noErr, newAggID != kAudioObjectUnknown else {
            AudioHardwareDestroyProcessTap(newTapID)
            self.tapObjectID = AudioObjectID(kAudioObjectUnknown)
            return false
        }
        self.aggregateDeviceID = newAggID

        // Read sample rate if available
        var sr: Float64 = 48_000
        var srSize = UInt32(MemoryLayout<Float64>.size)
        var srAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(newAggID, &srAddr, 0, nil, &srSize, &sr) == noErr, sr >= 8_000 {
            dspProcessor.updateSampleRate(sr)
        }

        let dsp = self.dspProcessor
        var newIOProcID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&newIOProcID, newAggID, nil) { _, inInputData, _, outOutputData, _ in
            let inBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            let outBuffers = UnsafeMutableAudioBufferListPointer(outOutputData)
            let outCount = outBuffers.count
            guard outCount > 0 else { return }

            let lastInChannels = inBuffers.last?.mNumberChannels ?? 0
            let outFirstChannels = outBuffers[0].mNumberChannels

            if let tapBuf = inBuffers.last,
               lastInChannels == 2,
               outCount >= 2,
               outFirstChannels == 1 {
                var outL = outBuffers[0]
                var outR = outBuffers[1]
                let inFrames = Int(tapBuf.mDataByteSize) / (2 * MemoryLayout<Float32>.size)
                let outLFrames = Int(outL.mDataByteSize) / MemoryLayout<Float32>.size
                let outRFrames = Int(outR.mDataByteSize) / MemoryLayout<Float32>.size
                let frameCount = min(inFrames, min(outLFrames, outRFrames))
                let outByteCount = frameCount * MemoryLayout<Float32>.size

                if frameCount > 0,
                   let inPtr = tapBuf.mData?.assumingMemoryBound(to: Float32.self),
                   let outLPtr = outL.mData?.assumingMemoryBound(to: Float32.self),
                   let outRPtr = outR.mData?.assumingMemoryBound(to: Float32.self) {
                    var zero: Float32 = 0
                    vDSP_vsadd(inPtr, 2, &zero, outLPtr, 1, vDSP_Length(frameCount))
                    vDSP_vsadd(inPtr.advanced(by: 1), 2, &zero, outRPtr, 1, vDSP_Length(frameCount))
                    dsp.processStereoPlanar(left: outLPtr, right: outRPtr, frameCount: frameCount)
                    outL.mDataByteSize = UInt32(outByteCount)
                    outR.mDataByteSize = UInt32(outByteCount)
                    outBuffers[0] = outL
                    outBuffers[1] = outR
                }
                return
            }

            if outCount == 1,
               outFirstChannels == 2,
               let tapBuf = inBuffers.last,
               tapBuf.mNumberChannels == 2 {
                var outBuf = outBuffers[0]
                let byteCount = min(Int(tapBuf.mDataByteSize), Int(outBuf.mDataByteSize))
                let frameCount = byteCount / (2 * MemoryLayout<Float32>.size)
                if frameCount > 0,
                   let inPtr = tapBuf.mData?.assumingMemoryBound(to: Float32.self),
                   let outPtr = outBuf.mData?.assumingMemoryBound(to: Float32.self) {
                    memcpy(outPtr, inPtr, byteCount)
                    dsp.processStereoInterleaved(outPtr, frameCount: frameCount)
                    outBuf.mDataByteSize = UInt32(byteCount)
                    outBuffers[0] = outBuf
                }
                return
            }

            let tapStart = inBuffers.count >= outCount ? (inBuffers.count - outCount) : 0
            let count = min(inBuffers.count - tapStart, outCount)
            for idx in 0..<count {
                let inBuf = inBuffers[tapStart + idx]
                var outBuf = outBuffers[idx]
                let byteCount = min(Int(inBuf.mDataByteSize), Int(outBuf.mDataByteSize))
                if byteCount > 0, let inPtr = inBuf.mData, let outPtr = outBuf.mData {
                    memcpy(outPtr, inPtr, byteCount)
                    outBuf.mDataByteSize = UInt32(byteCount)
                    outBuffers[idx] = outBuf
                }
            }
            if count >= 2,
               let outLPtr = outBuffers[0].mData?.assumingMemoryBound(to: Float32.self),
               let outRPtr = outBuffers[1].mData?.assumingMemoryBound(to: Float32.self) {
                let frameCount = min(Int(outBuffers[0].mDataByteSize), Int(outBuffers[1].mDataByteSize)) / MemoryLayout<Float32>.size
                if frameCount > 0 {
                    dsp.processStereoPlanar(left: outLPtr, right: outRPtr, frameCount: frameCount)
                }
            }
        }

        guard ioStatus == noErr, let validIOProc = newIOProcID else {
            AudioHardwareDestroyAggregateDevice(newAggID)
            AudioHardwareDestroyProcessTap(newTapID)
            self.aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
            self.tapObjectID = AudioObjectID(kAudioObjectUnknown)
            return false
        }
        self.ioProcID = validIOProc

        if AudioDeviceStart(newAggID, validIOProc) != noErr {
            AudioDeviceDestroyIOProcID(newAggID, validIOProc)
            AudioHardwareDestroyAggregateDevice(newAggID)
            AudioHardwareDestroyProcessTap(newTapID)
            self.ioProcID = nil
            self.aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
            self.tapObjectID = AudioObjectID(kAudioObjectUnknown)
            return false
        }

        self.currentOutputDeviceUID = outUID
        return true
    }

    func teardown() {
        currentOutputDeviceUID = nil
        if aggregateDeviceID != kAudioObjectUnknown {
            if let ioProcID {
                AudioDeviceStop(aggregateDeviceID, ioProcID)
                AudioDeviceDestroyIOProcID(aggregateDeviceID, ioProcID)
                self.ioProcID = nil
            }
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapObjectID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapObjectID)
            tapObjectID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    deinit {
        teardown()
    }
}

@Observable
@MainActor
final class AudioEqualizerEngine {
    static let shared = AudioEqualizerEngine()

    var isEQEnabled: Bool = false {
        didSet {
            guard !isInitializing else { return }
            persistSettings()
            syncDSPState()
        }
    }

    var selectedPreset: AudioEQPreset = .flat {
        didSet {
            guard !isInitializing else { return }
            if selectedPreset != .custom {
                let presetGains = selectedPreset.defaultBandGainsDB
                if bandGainsDB != presetGains {
                    bandGainsDB = presetGains
                }
            }
            persistSettings()
            syncDSPState()
        }
    }

    var bandGainsDB: [Float] = AudioEQPreset.flat.defaultBandGainsDB {
        didSet {
            guard !isInitializing else { return }
            if bandGainsDB.count != 10 {
                var normalized = Array(repeating: Float(0), count: 10)
                for i in 0..<min(10, bandGainsDB.count) {
                    normalized[i] = max(-12, min(12, bandGainsDB[i]))
                }
                bandGainsDB = normalized
                return
            }
            persistSettings()
            syncDSPState()
        }
    }

    var enableGlobalDSPTap: Bool = false {
        didSet {
            guard !isInitializing else { return }
            persistSettings()
            syncDSPState()
        }
    }

    /// Per-output device stereo balance (`-1...1`) and Mono downmix configuration, keyed by output UID.
    private(set) var outputDSPConfigs: [String: AudioOutputDSPConfig] = [:]

    @ObservationIgnored private var isInitializing = true
    @ObservationIgnored private let globalTap = GlobalAudioDSPTap()
    @ObservationIgnored private var terminationObserver: (any NSObjectProtocol)?

    private static let eqEnabledKey = "MonoHub_AudioEQ_Enabled"
    private static let eqPresetKey = "MonoHub_AudioEQ_Preset"
    private static let eqBandGainsKey = "MonoHub_AudioEQ_BandGains"
    private static let globalTapKey = "MonoHub_AudioEQ_GlobalTap"
    private static let outputConfigsKey = "MonoHub_AudioOutputDSPConfigs"

    private init() {
        let defaults = UserDefaults.standard
        self.isEQEnabled = defaults.bool(forKey: Self.eqEnabledKey)
        if let rawPreset = defaults.string(forKey: Self.eqPresetKey),
           let preset = AudioEQPreset(rawValue: rawPreset) {
            self.selectedPreset = preset
        }
        if let storedGains = defaults.array(forKey: Self.eqBandGainsKey) as? [Double], storedGains.count == 10 {
            self.bandGainsDB = storedGains.map { max(-12, min(12, Float($0))) }
        } else {
            self.bandGainsDB = self.selectedPreset.defaultBandGainsDB
        }
        self.enableGlobalDSPTap = defaults.bool(forKey: Self.globalTapKey)
        if let data = defaults.data(forKey: Self.outputConfigsKey),
           let decoded = try? JSONDecoder().decode([String: AudioOutputDSPConfig].self, from: data) {
            self.outputDSPConfigs = decoded
        }

        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                AudioEqualizerEngine.shared.teardownGlobalTap()
            }
        }
        isInitializing = false
    }

    func config(for outputUID: String?) -> AudioOutputDSPConfig {
        guard let outputUID, !outputUID.isEmpty else { return AudioOutputDSPConfig() }
        return outputDSPConfigs[outputUID] ?? AudioOutputDSPConfig()
    }

    var currentOutputConfig: AudioOutputDSPConfig {
        config(for: AudioDeviceManager.shared.currentOutputDevice?.uid)
    }

    var currentBalance: Float {
        currentOutputConfig.balance
    }

    var isCurrentOutputMono: Bool {
        currentOutputConfig.isMonoDownmix
    }

    func setBalance(_ balance: Float, for outputUID: String? = nil) {
        let targetUID = outputUID ?? AudioDeviceManager.shared.currentOutputDevice?.uid
        guard let targetUID, !targetUID.isEmpty else { return }
        let clamped = max(-1.0, min(1.0, balance))
        let snapped: Float = abs(clamped) < 0.025 ? 0.0 : clamped

        var cfg = outputDSPConfigs[targetUID] ?? AudioOutputDSPConfig()
        cfg.balance = snapped
        if cfg.isIdentity {
            outputDSPConfigs.removeValue(forKey: targetUID)
        } else {
            outputDSPConfigs[targetUID] = cfg
        }
        persistOutputConfigs()

        if !AppInfo.isRunningTests,
           let dev = AudioDeviceManager.shared.availableOutputDevices.first(where: { $0.uid == targetUID }) {
            Self.applyHardwareBalanceIfSupported(snapped, on: dev.id)
        }
        syncDSPState()
    }

    func setMonoDownmix(_ enabled: Bool, for outputUID: String? = nil) {
        let targetUID = outputUID ?? AudioDeviceManager.shared.currentOutputDevice?.uid
        guard let targetUID, !targetUID.isEmpty else { return }

        var cfg = outputDSPConfigs[targetUID] ?? AudioOutputDSPConfig()
        cfg.isMonoDownmix = enabled
        if cfg.isIdentity {
            outputDSPConfigs.removeValue(forKey: targetUID)
        } else {
            outputDSPConfigs[targetUID] = cfg
        }
        persistOutputConfigs()
        syncDSPState()
    }

    func resetBalanceAndMono(for outputUID: String? = nil) {
        let targetUID = outputUID ?? AudioDeviceManager.shared.currentOutputDevice?.uid
        guard let targetUID, !targetUID.isEmpty else { return }
        outputDSPConfigs.removeValue(forKey: targetUID)
        persistOutputConfigs()
        if !AppInfo.isRunningTests,
           let dev = AudioDeviceManager.shared.availableOutputDevices.first(where: { $0.uid == targetUID }) {
            Self.applyHardwareBalanceIfSupported(0.0, on: dev.id)
        }
        syncDSPState()
    }

    func selectPreset(_ preset: AudioEQPreset) {
        selectedPreset = preset
        if preset != .flat {
            isEQEnabled = true
        }
    }

    func setBandGain(_ gainDB: Float, at index: Int) {
        guard index >= 0 && index < 10 else { return }
        var updated = bandGainsDB
        updated[index] = max(-12.0, min(12.0, gainDB))
        selectedPreset = .custom
        bandGainsDB = updated
        if !isEQEnabled {
            isEQEnabled = true
        }
    }

    func resetEQ() {
        selectedPreset = .flat
        bandGainsDB = AudioEQPreset.flat.defaultBandGainsDB
        isEQEnabled = false
    }

    func currentSnapshot(for outputUID: String? = nil) -> AudioDSPSnapshot {
        let cfg = config(for: outputUID ?? AudioDeviceManager.shared.currentOutputDevice?.uid)
        return AudioDSPSnapshot(
            preset: isEQEnabled ? selectedPreset : .flat,
            bandGainsDB: isEQEnabled ? bandGainsDB : AudioEQPreset.flat.defaultBandGainsDB,
            compressorEnabled: isEQEnabled && selectedPreset.enablesCompressor,
            balance: cfg.balance,
            isMonoDownmix: cfg.isMonoDownmix
        )
    }

    func handleOutputDeviceChanged(to newOutputUID: String?) {
        if !AppInfo.isRunningTests,
           let uid = newOutputUID,
           let dev = AudioDeviceManager.shared.availableOutputDevices.first(where: { $0.uid == uid }) {
            let cfg = config(for: uid)
            Self.applyHardwareBalanceIfSupported(cfg.balance, on: dev.id)
        }
        syncDSPState()
    }

    func syncDSPState() {
        let currentOutUID = AudioDeviceManager.shared.currentOutputDevice?.uid
        let snapshot = currentSnapshot(for: currentOutUID)

        // Push updated DSP snapshot to all active per-app taps
        AudioProcessVolumeManager.shared.updateDSPOnActiveTaps(using: self)

        guard !AppInfo.isRunningTests else { return }

        // Global tap is active when explicitly enabled OR when Mono Downmix is enabled on current output
        let shouldRunGlobalTap = (enableGlobalDSPTap && snapshot.isEQActive) || snapshot.isMonoDownmix
        if shouldRunGlobalTap, let currentOutUID, !currentOutUID.isEmpty {
            _ = globalTap.configure(snapshot: snapshot, outputDeviceUID: currentOutUID, excludeProcessIDs: [])
        } else {
            globalTap.teardown()
        }
    }

    func teardownGlobalTap() {
        globalTap.teardown()
    }

    /// Applies stereo balance via CoreAudio `kAudioDevicePropertyStereoPan` if supported by the output device.
    /// `balance` in `-1...1` maps to pan `0.0...1.0` (0.5 = center).
    @discardableResult
    static func applyHardwareBalanceIfSupported(_ balance: Float, on deviceID: AudioObjectID) -> Bool {
        guard deviceID != kAudioObjectUnknown else { return false }
        var panAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStereoPan,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &panAddr) else { return false }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &panAddr, &settable) == noErr, settable.boolValue else {
            return false
        }
        var panValue = Float32((max(-1.0, min(1.0, balance)) + 1.0) * 0.5)
        let size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(deviceID, &panAddr, 0, nil, size, &panValue) == noErr
    }

    private func persistSettings() {
        guard !AppInfo.isRunningTests else { return }
        let defaults = UserDefaults.standard
        defaults.set(isEQEnabled, forKey: Self.eqEnabledKey)
        defaults.set(selectedPreset.rawValue, forKey: Self.eqPresetKey)
        defaults.set(bandGainsDB.map { Double($0) }, forKey: Self.eqBandGainsKey)
        defaults.set(enableGlobalDSPTap, forKey: Self.globalTapKey)
    }

    private func persistOutputConfigs() {
        guard !AppInfo.isRunningTests else { return }
        if let data = try? JSONEncoder().encode(outputDSPConfigs) {
            UserDefaults.standard.set(data, forKey: Self.outputConfigsKey)
        }
    }

#if DEBUG
    func resetForTests() {
        isEQEnabled = false
        selectedPreset = .flat
        bandGainsDB = AudioEQPreset.flat.defaultBandGainsDB
        enableGlobalDSPTap = false
        outputDSPConfigs.removeAll()
        globalTap.teardown()
    }
#endif
}
