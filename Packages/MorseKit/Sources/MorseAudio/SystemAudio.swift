import AVFoundation
import CoreAudio
import MorseCore

/// Everything the Mac plays except Morse, through a Core Audio tap. Nothing joins the call or
/// changes what's heard. macOS asks for System Audio Recording the first time, and until it's
/// allowed hands over silence, not an error.
public final class SystemAudio: AudioSource, @unchecked Sendable {
    // @unchecked: the IDs change only in `start` and `stop`, which their owner calls one at a time.
    private let queue = DispatchQueue(label: "fyi.savi.morse.system-audio", qos: .userInitiated)
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var reader: AudioDeviceIOProcID?

    public enum Failure: LocalizedError {
        case noOutput, refused(OSStatus)

        public var errorDescription: String? {
            switch self {
            case .noOutput: "No sound output found."
            case .refused(let status): "macOS refused the Mac's audio (\(status))."
            }
        }
    }

    public init() {}

    deinit { stop() }

    /// The output the Mac plays to now.
    private static var device: AudioObjectID {
        AudioHardware.value(AudioHardware.system, kAudioHardwarePropertyDefaultOutputDevice, 0)
    }

    /// The output and its rate. The tap keeps the ones it started with, so when this changes it needs a
    /// new start. Bluetooth headphones change rate when a microphone opens.
    public static var output: String? {
        let device = device
        let rate = AudioHardware.value(device, kAudioDevicePropertyNominalSampleRate, Float64(0))
        return AudioHardware.uid(of: device).map { "\($0) \(rate)" }
    }

    public func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        do {
            return try open(deliver)
        } catch {
            stop()
            throw error
        }
    }

    private func open(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        guard let output = AudioHardware.uid(of: Self.device) else { throw Failure.noOutput }
        let wanted = CATapDescription()
        wanted.name = "Morse meeting"
        wanted.processes = AudioHardware.process(getpid()).map { [$0] } ?? []
        wanted.isExclusive = true
        wanted.isPrivate = true
        wanted.isMixdown = true
        wanted.isMono = true
        wanted.muteBehavior = .unmuted
        wanted.deviceUID = output
        wanted.stream = 0
        try check(AudioHardwareCreateProcessTap(wanted, &tap))
        guard tap != kAudioObjectUnknown else { throw Failure.refused(kAudioHardwareBadObjectError) }

        let whole: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Morse meeting",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: wanted.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]
            ],
        ]
        try check(AudioHardwareCreateAggregateDevice(whole as CFDictionary, &device))

        let format = try self.format()
        let rate = format.sampleRate
        try check(
            AudioDeviceCreateIOProcIDWithBlock(&reader, device, queue) { _, input, time, _, _ in
                // The buffer is Core Audio's own and only good in here: `deliver` gets a copy.
                guard let borrowed = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil),
                    borrowed.frameLength > 0, let chunk = borrowed.copy() as? AVAudioPCMBuffer
                else { return }
                let stamp = time.pointee
                let start = stamp.mFlags.contains(.hostTimeValid) ? stamp.mHostTime : mach_absolute_time()
                deliver(chunk, start + AVAudioTime.hostTime(forSeconds: Double(chunk.frameLength) / rate))
            })
        try check(AudioDeviceStart(device, reader))
        return format
    }

    /// Bluetooth and USB outputs can take seconds to say what they play.
    private func format() throws -> AVAudioFormat {
        var stream = AudioStreamBasicDescription()
        var status = noErr
        for _ in 0..<40 {
            var address = AudioHardware.address(kAudioTapPropertyFormat)
            var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            status = AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &stream)
            if status != kAudioHardwareBadObjectError { break }
            usleep(75_000)
        }
        try check(status)
        guard let format = AVAudioFormat(streamDescription: &stream) else { throw RecorderError.unsupportedFormat }
        return format
    }

    public func stop() {
        if device != kAudioObjectUnknown {
            if let reader {
                AudioDeviceStop(device, reader)
                AudioDeviceDestroyIOProcID(device, reader)
                // A chunk already on its way must not reach the next tap's format.
                queue.sync {}
            }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        reader = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    private func check(_ status: OSStatus) throws {
        guard status == noErr else { throw Failure.refused(status) }
    }
}
