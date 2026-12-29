import AppKit
import MorseAudio

/// Notices calls starting and ending. It sleeps until some app opens a microphone, then looks every
/// two seconds at which apps are using audio, never at the audio.
public final class CallWatcher: @unchecked Sendable {
    // @unchecked: everything below is touched only on `queue`.
    private let queue = DispatchQueue(label: "fyi.savi.morse.calls", qos: .utility)
    private let event: @Sendable (CallEvent) -> Void
    private var detector = CallDetector()
    private var calls: Set<Call> = []
    private lazy var mic = MicrophoneUse(on: queue) { [weak self] in self?.wake() }
    private var watching = false
    private var looking = false

    public init(event: @escaping @Sendable (CallEvent) -> Void) { self.event = event }

    public func start() {
        queue.async { [self] in
            guard !watching else { return }
            watching = true
            wake()
        }
    }

    public func stop() {
        queue.async { [self] in
            guard watching else { return }
            watching = false
            mic.stop()
            detector = CallDetector()
            calls = []
        }
    }

    private func wake() {
        guard watching else { return }
        mic.follow()
        guard !looking else { return }
        looking = true
        look()
    }

    private func look() {
        guard watching else { return looking = false }
        let users = AudioHardware.users()
        for event in detector.update(Self.sightings(users, during: calls), cameraOn: AudioHardware.cameraOn(), at: .now)
        {
            switch event {
            case .started(let call): calls.insert(call)
            case .ended(let call): calls.remove(call)
            }
            self.event(event)
        }
        // Morse's own dictation counts: a call that starts during it opens no mic of its own to wake this.
        guard detector.isTracking || AudioHardware.micOn() else { return looking = false }
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.look() }
    }

    /// What the user means by "take notes now": a call under way in an app Morse knows, or else the
    /// name of whatever app is on the mic or making sound.
    static func now() -> (call: Call?, app: String?) {
        let users = AudioHardware.users()
        if let call = sightings(users, during: []).first(where: \.usesMic)?.call { return (call, nil) }
        let names = (users.filter(\.usesMic) + users.filter { !$0.usesMic }).lazy.compactMap { user -> String? in
            // A browser's or an Electron app's sound comes from a helper named after it.
            let owner = NSWorkspace.shared.runningApplications.first { app in
                app.activationPolicy == .regular
                    && app.bundleIdentifier.map { Bundles.belongs(user.bundleID, to: $0) } == true
            }
            return owner?.localizedName
        }
        return (nil, names.first)
    }

    private static func sightings(_ users: [AudioHardware.User], during calls: Set<Call>) -> [Sighting] {
        var found: [Call: Sighting] = [:]
        func add(_ call: Call, mic: Bool, audio: Bool) {
            var sighting = found[call] ?? Sighting(call: call, usesMic: false, playsAudio: false)
            sighting.usesMic = sighting.usesMic || mic
            sighting.playsAudio = sighting.playsAudio || audio
            found[call] = sighting
        }
        for user in users {
            if let platform = MeetingPlatform.app(user.bundleID), let app = platform.running() {
                add(Call(platform: platform.id, bundleID: app), mic: user.usesMic, audio: user.playsAudio)
            }
        }
        let browsers = Dictionary(grouping: users) { Bundles.browser($0.bundleID) }
        for case (let browser?, let users) in browsers {
            let mic = users.contains(where: \.usesMic), audio = users.contains(where: \.playsAudio)
            let known = calls.filter { $0.bundleID == browser }
            // Reading its pages is only worth it while it could be in a call.
            guard mic || !known.isEmpty else { continue }
            let open = MeetingWindow.pages(of: browser)
            for platform in open { add(Call(platform: platform, bundleID: browser), mic: mic, audio: audio) }
            // The call goes on behind another tab, which hides its address.
            for call in known where !open.contains(call.platform) { add(call, mic: mic, audio: false) }
        }
        return Array(found.values)
    }
}

extension MeetingPlatform {
    fileprivate func running() -> String? {
        apps.first { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    }
}
