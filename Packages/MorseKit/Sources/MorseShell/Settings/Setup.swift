import Foundation

/// The next prompt follows the current macOS grants, including after a visit to System Settings.
public struct Setup: Equatable, Sendable {
    public enum Mic: Equatable, Sendable { case notAsked, allowed, denied }

    public var mic: Mic
    public var accessibility: Bool
    public init(mic: Mic, accessibility: Bool) {
        self.mic = mic
        self.accessibility = accessibility
    }

    public var micDone: Bool { mic == .allowed }

    /// Only for someone who has never dictated, and only the first time:
    /// closing it early never brings it back.
    public static func opensAtLaunch(hasDictated: Bool, shown: Bool) -> Bool {
        !hasDictated && !shown
    }

    /// Only an explicit restart from the permission step resumes setup, once.
    private static let resumeKey = "resumeAccessibilitySetup"

    public static func requestResume(in defaults: UserDefaults) {
        defaults.set(true, forKey: resumeKey)
    }

    public static func takeResume(in defaults: UserDefaults) -> Bool {
        guard defaults.bool(forKey: resumeKey) else { return false }
        defaults.removeObject(forKey: resumeKey)
        return true
    }

    /// Practice follows the same tap/hold distinction as the global dictation trigger.
    public static func tryIt(tap: String?, hold: String?, download: Pill.Download?) -> String {
        if let download { return download.message }
        if let tap { return "Tap \(tap) and say a few words. Tap again to finish." }
        if let hold { return "Hold \(hold) and say a few words. Release to finish." }
        return "Choose your dictation shortcut."
    }

    public static func listening(tap: String?, handsFree: Bool) -> String {
        if handsFree, let tap { return "Tap \(tap) again to finish." }
        return handsFree ? "Click the pill to finish." : "Release your shortcut to finish."
    }
}

extension Setup {
    public enum Page: Equatable, Sendable {
        case welcome, microphone, accessibility, example, providers, practice, draft, result, confirm, finish, goodbye
    }

    public var nextPermission: Page {
        if !micDone { return .microphone }
        return accessibility ? .example : .accessibility
    }
}
