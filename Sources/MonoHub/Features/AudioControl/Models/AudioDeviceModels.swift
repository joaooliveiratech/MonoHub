import Foundation
public import CoreAudio

public enum AudioTransportType: Sendable, Hashable {
    case builtIn
    case bluetooth
    case hdmi
    case displayPort
    case usb
    case airPlay
    case virtual
    case continuity
    case other(UInt32)

    public init(rawValue: UInt32) {
        switch rawValue {
        case kAudioDeviceTransportTypeBuiltIn: self = .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: self = .bluetooth
        case kAudioDeviceTransportTypeHDMI: self = .hdmi
        case kAudioDeviceTransportTypeDisplayPort: self = .displayPort
        case kAudioDeviceTransportTypeUSB: self = .usb
        case kAudioDeviceTransportTypeAirPlay: self = .airPlay
        case kAudioDeviceTransportTypeVirtual: self = .virtual
        case kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless:
            self = .continuity
        default: self = .other(rawValue)
        }
    }

    var localizedLabel: String {
        switch self {
        case .builtIn: return localized("Built-in")
        case .bluetooth: return localized("Bluetooth")
        case .hdmi: return localized("HDMI")
        case .displayPort: return localized("DisplayPort")
        case .usb: return localized("USB")
        case .airPlay: return localized("AirPlay")
        case .virtual: return localized("Virtual")
        case .continuity: return localized("Continuity")
        case .other: return localized("External")
        }
    }
}

public struct AudioDeviceInfo: Identifiable, Hashable, Sendable {
    public let id: AudioDeviceID
    public let uid: String
    public let name: String
    public let isInput: Bool
    public let isOutput: Bool
    public let transportType: AudioTransportType

    public init(
        id: AudioDeviceID,
        uid: String,
        name: String,
        isInput: Bool,
        isOutput: Bool,
        transportType: AudioTransportType
    ) {
        self.id = id
        self.uid = uid
        self.name = name
        self.isInput = isInput
        self.isOutput = isOutput
        self.transportType = transportType
    }

    public var iconName: String {
        let lower = name.lowercased()
        if lower.contains("airpods max") {
            return "airpodsmax"
        } else if lower.contains("airpods pro") {
            return "airpodspro"
        } else if lower.contains("airpods") {
            return "airpods"
        } else if lower.contains("beats") {
            return "headphones"
        } else if lower.contains("headphone") || lower.contains("fone") {
            return "headphones"
        }

        switch transportType {
        case .bluetooth:
            return isInput ? "mic.fill" : "headphones"
        case .builtIn:
            return isInput ? "mic.fill" : "laptopcomputer"
        case .hdmi, .displayPort:
            return "display"
        case .airPlay:
            return "airplayaudio"
        case .usb:
            return isInput ? "mic.fill" : "speaker.wave.2.fill"
        case .continuity:
            return "iphone"
        case .virtual:
            return "slider.horizontal.2.square"
        case .other:
            return isInput ? "mic.fill" : "speaker.wave.2.fill"
        }
    }
}
