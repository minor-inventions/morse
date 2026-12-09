import CoreAudio
import Foundation

/// Where sound goes out, as far as cutting in by voice cares (ADR 0040): through headphones
/// the mic never hears Morse, so loudness alone means the user is talking. Read from Core
/// Audio's default output device; no permission.
public enum OutputDevice {
    /// Headphones, a headset or earbuds: a Bluetooth or USB output, or the built-in output
    /// with something in the headphone jack. A Bluetooth speaker counts too; nothing tells
    /// them apart.
    public static var isHeadphones: Bool {
        guard let device = defaultOutput else { return false }
        switch transport(device) {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeUSB:
            return true
        case kAudioDeviceTransportTypeBuiltIn:
            return dataSource(device) == headphoneJack
        default:
            return false
        }
    }

    /// What kind of output it is, for the log: "headphones", "bluetooth", "usb", "built-in
    /// speakers", "display" (HDMI or DisplayPort, a monitor's speakers), "airplay" or "other".
    public static var kind: String {
        guard let device = defaultOutput else { return "none" }
        switch transport(device) {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "bluetooth"
        case kAudioDeviceTransportTypeUSB: return "usb"
        case kAudioDeviceTransportTypeBuiltIn:
            return dataSource(device) == headphoneJack ? "headphones" : "built-in speakers"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplay"
        default: return "other"
        }
    }

    /// The built-in output's data source with headphones plugged in: 'hdpn'.
    static let headphoneJack: UInt32 = 0x6864_706E

    private static var defaultOutput: AudioDeviceID? {
        var device = AudioDeviceID(0)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != 0 ? device : nil
    }

    private static func transport(_ device: AudioDeviceID) -> UInt32 {
        property(device, kAudioDevicePropertyTransportType, scope: kAudioObjectPropertyScopeGlobal) ?? 0
    }

    private static func dataSource(_ device: AudioDeviceID) -> UInt32? {
        property(device, kAudioDevicePropertyDataSource, scope: kAudioDevicePropertyScopeOutput)
    }

    private static func property(
        _ device: AudioDeviceID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope
    )
        -> UInt32?
    {
        var value = UInt32(0)
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }
}
