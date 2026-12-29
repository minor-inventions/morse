import Foundation

/// A call in one app: Zoom's own, or a Meet page in Chrome.
public struct Call: Hashable, Sendable {
    public let platform: String
    /// The app it's in, which for a page is the browser.
    public let bundleID: String

    public init(platform: String, bundleID: String) {
        (self.platform, self.bundleID) = (platform, bundleID)
    }
}

/// A meeting app using audio right now.
struct Sighting: Equatable, Sendable {
    let call: Call
    var usesMic: Bool
    var playsAudio: Bool
}

public enum CallEvent: Equatable, Sendable {
    case started(Call)
    case ended(Call)
}

/// Turns looks at who is using audio into calls starting and ending.
///
/// A call starts once a meeting app has used the mic for `confirm` seconds while it plays audio or
/// a camera is on, so a mic test isn't one. It lasts while the app uses the mic or still plays
/// audio, since some let go of the mic on mute, and ends after `linger` seconds of neither, so
/// switching headphones doesn't split it.
struct CallDetector: Sendable {
    var confirm: TimeInterval = 5
    var linger: TimeInterval = 20
    private var candidates: [Call: Date] = [:]
    private var calls: [Call: Date] = [:]

    init() {}

    var isTracking: Bool { !candidates.isEmpty || !calls.isEmpty }

    mutating func update(_ sightings: [Sighting], cameraOn: Bool, at now: Date) -> [CallEvent] {
        var events: [CallEvent] = []
        for (call, last) in calls {
            if sightings.contains(where: { $0.call == call && ($0.usesMic || $0.playsAudio) }) {
                calls[call] = now
            } else if now.timeIntervalSince(last) >= linger {
                calls[call] = nil
                events.append(.ended(call))
            }
        }
        let live = Set(sightings.filter { $0.usesMic && ($0.playsAudio || cameraOn) }.map(\.call))
        candidates = candidates.filter { live.contains($0.key) }
        for call in live where calls[call] == nil {
            let since = candidates[call] ?? now
            if now.timeIntervalSince(since) >= confirm {
                candidates[call] = nil
                calls[call] = now
                events.append(.started(call))
            } else {
                candidates[call] = since
            }
        }
        return events
    }
}
