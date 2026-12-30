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

    static func device(_ uid: String) -> AudioObjectID? {
        objects(kAudioHardwarePropertyDevices).first { self.uid(of: $0) == uid }
    }

    static func inputs() -> [AudioObjectID] {
        objects(kAudioHardwarePropertyDevices).filter { device in
            var address = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
            var size: UInt32 = 0
            return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
        }
    }

    /// Whether any app, Morse too, has a microphone open.
    public static func micOn() -> Bool {
        inputs().contains { value($0, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) != 0 }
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

/// Says when a microphone starts or stops being used, by any app. Keep it as long as the app:
/// Core Audio may still be calling it as `stop` returns.
public final class MicrophoneUse: @unchecked Sendable {
    // @unchecked: `watched` and `following` are touched only on `queue`.
    private let queue: DispatchQueue
    private var watched: [AudioObjectID] = []
    private var following = false
    private let changed: @Sendable () -> Void
    // Not the block kind: Swift wraps a block anew on each call, so Core Audio never finds the one
    // to remove, and says it did.
    private static let listener: AudioObjectPropertyListenerProc = { _, _, _, client in
        guard let client else { return noErr }
        let use = Unmanaged<MicrophoneUse>.fromOpaque(client).takeUnretainedValue()
        use.queue.async(execute: use.changed)
        return noErr
    }

    public init(on queue: DispatchQueue, changed: @escaping @Sendable () -> Void) {
        self.queue = queue
        self.changed = changed
    }

    /// Call on `queue`, at the start and after each change: mics come and go.
    public func follow() {
        if !following { listen(AudioHardware.system, kAudioHardwarePropertyDevices) }
        following = true
        watch(AudioHardware.inputs())
    }

    public func stop() {
        if following { ignore(AudioHardware.system, kAudioHardwarePropertyDevices) }
        following = false
        watch([])
    }

    private func watch(_ now: [AudioObjectID]) {
        for mic in watched where !now.contains(mic) { ignore(mic, kAudioDevicePropertyDeviceIsRunningSomewhere) }
        for mic in now where !watched.contains(mic) { listen(mic, kAudioDevicePropertyDeviceIsRunningSomewhere) }
        watched = now
    }

    private func listen(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) {
        var address = AudioHardware.address(selector)
        AudioObjectAddPropertyListener(object, &address, Self.listener, Unmanaged.passUnretained(self).toOpaque())
    }

    private func ignore(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) {
        var address = AudioHardware.address(selector)
        AudioObjectRemovePropertyListener(object, &address, Self.listener, Unmanaged.passUnretained(self).toOpaque())
    }
}
