import AudioToolbox
import CoreAudio
import Foundation

/// What `QuietSound` needs of the Mac's sound. A test stands in for it.
protocol PlayingSound: Sendable {
    /// Something is playing, and it isn't a call.
    var mayQuiet: Bool { get }
    /// The output in use, by a name that lasts.
    var output: String? { get }
    /// 0 to 1. Nil when the output has no volume of its own.
    func level(of output: String) -> Float?
    func set(_ level: Float, on output: String) -> Bool
}

/// Turns down what the Mac plays while the user dictates, and back up after, if they turned that on. The
/// idea is Hex's (`media_guard.blood`, MIT).
public final class QuietSound: @unchecked Sendable {
    // @unchecked: UserDefaults is safe to share, and `turn` and the saved level are touched only on `queue`.
    public static let key = "quietWhileDictating"
    private static let savedKey = "quietSoundWas"
    /// A key held for a shortcut, not to talk, is up again by now.
    static let wait = 0.3
    private static let share: Float = 0.2
    /// How far off a level can read back.
    private static let slack: Float = 0.01

    private let queue = DispatchQueue(label: "fyi.savi.morse.quiet", qos: .userInitiated)
    private let defaults: UserDefaults
    private let sound: any PlayingSound
    private let wait: Double
    private var turn = 0

    /// Turns back up what a crash left turned down.
    public convenience init(defaults: UserDefaults) {
        self.init(defaults: defaults, sound: MacPlayingSound(), wait: Self.wait)
        queue.async { self.restore() }
    }

    init(defaults: UserDefaults, sound: any PlayingSound, wait: Double) {
        (self.defaults, self.sound, self.wait) = (defaults, sound, wait)
    }

    /// Returns at once: nothing here may hold up the mic or the paste.
    public func begin() {
        guard defaults.bool(forKey: Self.key) else { return }
        queue.async { [self] in
            turn += 1
            let mine = turn
            queue.asyncAfter(deadline: .now() + wait) { [self] in
                if turn == mine { quiet() }
            }
        }
    }

    public func end() {
        queue.async { [self] in
            turn += 1
            restore()
        }
    }

    /// Returns once the sound is back up. For quitting.
    public func finish() async {
        end()
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    private func quiet() {
        restore()
        guard sound.mayQuiet, let output = sound.output, saved[output] == nil, let was = sound.level(of: output),
            was > Self.slack
        else { return }
        if !fade(to: was * Self.share, on: output, was: was) { restore() }
    }

    /// An unplugged output keeps its entry, and is put right once it's back.
    private func restore() {
        for (output, entry) in saved {
            guard let was = entry["was"], let low = entry["low"], let high = entry["high"] else {
                saved[output] = nil
                continue
            }
            guard let now = sound.level(of: output) else { continue }
            // Anywhere else, the user moved it since: theirs wins.
            if now > low - Self.slack, now < high + Self.slack, !fade(to: was, on: output, was: was) { continue }
            saved[output] = nil
        }
    }

    /// Notes where each step can leave the output before taking it, so a crash on the way can't leave the Mac
    /// quiet. Some outputs settle on a level near the one asked for.
    private func fade(to: Float, on output: String, was: Float) -> Bool {
        guard let from = sound.level(of: output) else { return false }
        var now = from
        for step in 1...6 {
            let next = from + (to - from) * Float(step) / 6
            saved[output] = ["was": was, "low": min(now, next), "high": max(now, next)]
            guard sound.set(next, on: output) else { return false }
            now = sound.level(of: output) ?? next
            saved[output] = ["was": was, "low": min(now, next), "high": max(now, next)]
            if step < 6 { usleep(15_000) }
        }
        return true
    }

    /// The outputs turned down: the level each had, and between which two Morse left it.
    private var saved: [String: [String: Float]] {
        get { defaults.dictionary(forKey: Self.savedKey) as? [String: [String: Float]] ?? [:] }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: Self.savedKey)
            } else {
                defaults.set(newValue, forKey: Self.savedKey)
            }
        }
    }

    /// Waits for what was asked so far.
    func settle() { queue.sync {} }
}

struct MacPlayingSound: PlayingSound {
    var mayQuiet: Bool {
        let users = AudioHardware.users()
        // An app that plays and listens is on a call: the user still needs to hear it.
        return users.contains(where: \.playsAudio) && !users.contains { $0.playsAudio && $0.usesMic }
    }

    var output: String? {
        AudioHardware.uid(of: AudioHardware.value(AudioHardware.system, kAudioHardwarePropertyDefaultOutputDevice, 0))
    }

    func level(of output: String) -> Float? {
        guard let device = AudioHardware.device(output) else { return nil }
        var (address, level, size) = (Self.volume, Float32(0), UInt32(MemoryLayout<Float32>.size))
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &level) == noErr ? level : nil
    }

    func set(_ level: Float, on output: String) -> Bool {
        guard let device = AudioHardware.device(output) else { return false }
        var (address, level, settable) = (Self.volume, Float32(level), DarwinBoolean(false))
        guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else {
            return false
        }
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &level) == noErr
    }

    /// One volume over all of the output's channels, as the Sound settings show it.
    private static let volume = AudioHardware.address(
        kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioObjectPropertyScopeOutput)
}
