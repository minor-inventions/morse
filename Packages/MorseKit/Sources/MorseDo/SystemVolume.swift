import AudioToolbox
import CoreAudio

/// The Mac's own sound, for `volume` lines: the volume keys can't be sent to one app, so Morse sets
/// the output itself.
public enum VolumeStep: Sendable, Equatable {
    /// Up or down by this much, of 100.
    case by(Int)
    /// To this, 0 to 100.
    case to(Int)
    case mute(Bool)

    /// `volume down`, with no amount: about one and a half presses of the key.
    static let nudge = 10

    /// The volume it leaves `now` at.
    func level(from now: Int) -> Int {
        switch self {
        case .by(let change): min(100, max(0, now + change))
        case .to(let level): level
        case .mute: now
        }
    }

    /// `volume up [N]`, `volume down [N]`, `volume N`, `volume mute`, `volume unmute`.
    static func read(_ arguments: inout Arguments) throws(LineError) -> VolumeStep {
        let word = try arguments.word("up, down, mute, unmute or 0 to 100").lowercased()
        switch word {
        case "mute": return .mute(true)
        case "unmute": return .mute(false)
        case "up", "down":
            var change = nudge
            if let amount = arguments.optionalWord() { change = try percent(amount) }
            return .by(word == "up" ? change : -change)
        default: return .to(try percent(word))
        }
    }

    private static func percent(_ word: String) throws(LineError) -> Int {
        guard let number = digits(word.hasSuffix("%") ? word.dropLast() : word[...]), (0...100).contains(number)
        else { throw LineError("volume takes up, down, mute, unmute or 0 to 100") }
        return number
    }
}

/// Where the sound goes, and how loud it is.
public protocol SoundOutput: Sendable {
    /// 0 to 100, or nil when this output has no volume to set (many HDMI screens).
    var level: Int? { get }
    var muted: Bool? { get }
    func set(level: Int) -> Bool
    func set(muted: Bool) -> Bool
}

extension VolumeStep {
    func perform(on output: any SoundOutput) throws -> String {
        let none = StepRefusal("this Mac's sound output has no volume Morse can set: the user sets it on the device")
        if case .mute(let on) = self {
            guard output.set(muted: on) else { throw none }
            return on ? "muted the sound" : "unmuted the sound"
        }
        guard let now = output.level else { throw none }
        let level = level(from: now)
        guard output.set(level: level) else { throw none }
        // Turned up or set while muted, it should be heard, as with the keys. Turned down, it stays silent.
        if level > 0, level > now || self == .to(level), output.muted == true { _ = output.set(muted: false) }
        return "set the volume from \(now) to \(level) of 100"
    }
}

/// The Mac's default output, through Core Audio.
public struct MacSound: SoundOutput {
    public init() {}

    public var level: Int? {
        var level = Float32(0)
        return Self.read(Self.volume, &level) ? Int((level * 100).rounded()) : nil
    }

    public var muted: Bool? {
        var muted = UInt32(0)
        return Self.read(Self.mute, &muted) ? muted != 0 : nil
    }

    public func set(level: Int) -> Bool { Self.write(Self.volume, Float32(level) / 100) }

    public func set(muted: Bool) -> Bool { Self.write(Self.mute, UInt32(muted ? 1 : 0)) }

    /// One volume over all of the output's channels, as the Sound settings show it.
    private static let volume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    private static let mute = kAudioDevicePropertyMute

    private static func address(_ property: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope)
        -> AudioObjectPropertyAddress
    {
        AudioObjectPropertyAddress(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static var device: AudioObjectID? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var from = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &from, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private static func read<Value: BitwiseCopyable>(_ property: AudioObjectPropertySelector, _ value: inout Value)
        -> Bool
    {
        guard let device else { return false }
        var from = address(property, kAudioDevicePropertyScopeOutput), size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(device, &from, 0, nil, &size, &value) == noErr
    }

    private static func write<Value: BitwiseCopyable>(_ property: AudioObjectPropertySelector, _ value: Value) -> Bool {
        guard let device else { return false }
        var to = address(property, kAudioDevicePropertyScopeOutput), settable = DarwinBoolean(false), value = value
        guard AudioObjectIsPropertySettable(device, &to, &settable) == noErr, settable.boolValue else { return false }
        return AudioObjectSetPropertyData(device, &to, 0, nil, UInt32(MemoryLayout<Value>.size), &value) == noErr
    }
}
