import Foundation

/// The next prompt follows the current macOS grants, including after a visit to System Settings.
public struct Setup: Equatable, Sendable {
    public enum Mic: Equatable, Sendable { case notAsked, allowed, denied }

    public private(set) var pending: PrivacyPage?
    public private(set) var recovered: PrivacyPage?
    public private(set) var justCompleted = false
    public private(set) var mic: Mic
    public private(set) var accessibility: Bool
    public init(mic: Mic = .notAsked, accessibility: Bool = false) {
        self.mic = mic
        self.accessibility = accessibility
    }

    public static let required: [PrivacyPage] = [.microphone, .accessibility]

    public func allowed(_ page: PrivacyPage) -> Bool {
        switch page {
        case .accessibility: accessibility
        case .microphone: mic == .allowed
        }
    }

    public var missing: PrivacyPage? { Self.required.first { !allowed($0) } }

    /// Leaving the permissions step: nothing is being waited for.
    public mutating func cancelRequest() {
        justCompleted = false
        pending = nil
    }

    public mutating func request(_ page: PrivacyPage) {
        guard !allowed(page) else { return }
        pending = page
    }

    public func waiting(for page: PrivacyPage) -> Bool { pending == page }

    public func offersReopen(for page: PrivacyPage) -> Bool {
        waiting(for: page) && page.takesDrag && recovered != page
    }

    /// A drop only tells us the drag was accepted. Only these live checks grant access.
    public mutating func refresh(mic: Mic, accessibility: Bool) {
        self.mic = mic
        self.accessibility = accessibility
        if missing != nil { justCompleted = false }
        if let pending, allowed(pending) {
            justCompleted = missing == nil
            self.pending = nil
        }
        if let recovered, allowed(recovered) { self.recovered = nil }
    }

    /// Save only the interrupted action on quit. Always re-read grants in the new process.
    private static let checkpointKey = "interruptedMacSetup"
    private static let paste = "paste"

    public func saveOnQuit(in defaults: UserDefaults) {
        if pending == .accessibility { defaults.set(Self.paste, forKey: Self.checkpointKey) }
    }

    public static func resume(in defaults: UserDefaults) -> Setup? {
        defer { defaults.removeObject(forKey: checkpointKey) }
        let legacy = takeResume(in: defaults)
        guard defaults.string(forKey: checkpointKey) == paste || legacy else { return nil }
        var setup = Setup()
        setup.recovered = .accessibility
        return setup
    }

    /// Only for someone who has never dictated, and only the first time:
    /// closing it early never brings it back.
    public static func opensAtLaunch(hasDictated: Bool, shown: Bool) -> Bool {
        !hasDictated && !shown
    }

    /// Support the old Accessibility checkpoint and the standalone relaunch test.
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
        case welcome, microphone, accessibility, providers, practice, draft, result, confirm, finish, goodbye
    }

    public var nextPermission: Page {
        switch missing {
        case .microphone: return .microphone
        case .accessibility: return .accessibility
        case nil: return .practice
        }
    }
}

extension Setup {
    /// The rehearsal uses sample notes only. Commit the preference after the last step.
    public enum MeetingStep: Int, Sendable, CaseIterable {
        case preference, consent, practice, recording, notes

        public var back: Self? { Self(rawValue: rawValue - 1) }
        public var next: Self? { Self(rawValue: rawValue + 1) }
    }
}
