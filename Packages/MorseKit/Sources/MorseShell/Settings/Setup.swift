/// The first-launch setup screen: two permissions, then words on the try-it page.
/// Built from what macOS says now, so each line ticks itself off once allowed.
public struct Setup: Equatable, Sendable {
    public enum Mic: Equatable, Sendable { case notAsked, allowed, denied }

    public var mic: Mic
    public var accessibility: Bool
    /// A dictation landed on the try-it page.
    public var landed: Bool

    public init(mic: Mic, accessibility: Bool, landed: Bool) {
        self.mic = mic
        self.accessibility = accessibility
        self.landed = landed
    }

    public var micDone: Bool { mic == .allowed }
    public var accessibilityDone: Bool { accessibility }
    /// Both allowed and the words landed: the heading changes and Done shows.
    public var finished: Bool { micDone && accessibilityDone && landed }

    public var heading: String { finished ? "That’s it." : "Two things, then talk." }

    /// Only for someone who has never dictated, and only the first time:
    /// closing it early never brings it back.
    public static func opensAtLaunch(hasDictated: Bool, shown: Bool) -> Bool {
        !hasDictated && !shown
    }

    public func practicePrompt(key: String?, download: Pill.Download?) -> String {
        switch mic {
        case .notAsked: return "Allow microphone access to try dictation."
        case .denied: return "Turn on Microphone for Morse in System Settings."
        case .allowed: break
        }
        guard accessibility else { return "Allow Accessibility so Morse can paste here." }
        guard let key else { return "Set a shortcut above to try dictation." }
        return Self.tryIt(key: key, download: download)
    }

    /// What the try-it page says before anything is typed. While the speech model is still
    /// arriving, the key would do nothing yet, so it says how far along it is first.
    public static func tryIt(key: String?, download: Pill.Download?) -> String {
        let key = key ?? "your key"
        guard let download else { return "Hold \(key) and say anything." }
        return "\(download.message). Then hold \(key) and say anything."
    }
}
