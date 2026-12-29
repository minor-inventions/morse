import CoreAudio
import CoreMediaIO
import Foundation

/// Who is using the Mac's microphones and speakers. Reading it needs no permission and touches
/// no audio.
public enum AudioHardware {
    public struct User: Equatable, Sendable {
        public let pid: pid_t
        public let bundleID: String
        public let usesMic: Bool
        public let playsAudio: Bool
    }

    static let system = AudioObjectID(kAudioObjectSystemObject)

    /// Every other process with a mic or speaker stream running.
    public static func users() -> [User] {
        objects(kAudioHardwarePropertyProcessObjectList).compactMap { object in
            let mic: UInt32 = value(object, kAudioProcessPropertyIsRunningInput, 0)
            let speaker: UInt32 = value(object, kAudioProcessPropertyIsRunningOutput, 0)
            let pid: pid_t = value(object, kAudioProcessPropertyPID, 0)
            guard mic != 0 || speaker != 0, pid != getpid() else { return nil }
            return User(
                pid: pid, bundleID: string(object, kAudioProcessPropertyBundleID) ?? "", usesMic: mic != 0,
                playsAudio: speaker != 0)
        }
    }

    static func process(_ pid: pid_t) -> AudioObjectID? {
        objects(kAudioHardwarePropertyProcessObjectList).first { value($0, kAudioProcessPropertyPID, pid_t(0)) == pid }
    }

    static func uid(of device: AudioObjectID) -> String? {
        device == kAudioObjectUnknown ? nil : string(device, kAudioDevicePropertyDeviceUID)
    }

    static func inputs() -> [AudioObjectID] {
        objects(kAudioHardwarePropertyDevices).filter { device in
            var address = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
            var size: UInt32 = 0
            return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
        }
    }

    /// Whether any app has a camera on. macOS doesn't say which.
    public static func cameraOn() -> Bool {
        func address(_ selector: Int) -> CMIOObjectPropertyAddress {
            CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(selector),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        }
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var list = address(kCMIOHardwarePropertyDevices)
        var size: UInt32 = 0
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return false }
        var cameras = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        guard CMIOObjectGetPropertyData(system, &list, 0, nil, size, &used, &cameras) == noErr else { return false }
        return cameras.contains { camera in
            var running = address(kCMIODevicePropertyDeviceIsRunningSomewhere)
            var on: UInt32 = 0
            let size = UInt32(MemoryLayout<UInt32>.size)
            return CMIOObjectGetPropertyData(camera, &running, 0, nil, size, &used, &on) == noErr && on != 0
        }
    }

    static func address(
        _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func value<T: BitwiseCopyable>(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ missing: T
    ) -> T {
        var address = address(selector)
        var value = missing
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : missing
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func objects(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return [] }
        return list
    }
}

/// Says when a microphone starts or stops being used, by any app.
public final class MicrophoneUse: @unchecked Sendable {
    // @unchecked: `watched` is touched only on `queue`.
    private let queue: DispatchQueue
    private var watched: [AudioObjectID] = []
    private let changed: AudioObjectPropertyListenerBlock

    public init(on queue: DispatchQueue, changed: @escaping @Sendable () -> Void) {
        self.queue = queue
        self.changed = { _, _ in changed() }
    }

    /// Call on `queue`, at the start and after each change: mics come and go.
    public func follow() {
        var list = AudioHardware.address(kAudioHardwarePropertyDevices)
        if watched.isEmpty { AudioObjectAddPropertyListenerBlock(AudioHardware.system, &list, queue, changed) }
        watch(AudioHardware.inputs())
    }

    public func stop() {
        var list = AudioHardware.address(kAudioHardwarePropertyDevices)
        AudioObjectRemovePropertyListenerBlock(AudioHardware.system, &list, queue, changed)
        watch([])
    }

    private func watch(_ now: [AudioObjectID]) {
        var address = AudioHardware.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        for mic in watched where !now.contains(mic) {
            AudioObjectRemovePropertyListenerBlock(mic, &address, queue, changed)
        }
        for mic in now where !watched.contains(mic) {
            AudioObjectAddPropertyListenerBlock(mic, &address, queue, changed)
        }
        watched = now
    }
}
