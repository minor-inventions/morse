import Foundation

/// The next prompt follows the current macOS grants, including after a visit to System Settings.
public struct Setup: Equatable, Sendable {
    public enum Mic: Equatable, Sendable { case notAsked, allowed, denied }

    public enum Mode: Sendable { case computer, dictation }
    public private(set) var mode: Mode
    public private(set) var pending: PrivacyPage?
    public private(set) var recovered: PrivacyPage?
    public private(set) var justCompleted = false
    /// Settings can report a screen grant after the user has opened another row.
    /// Only a fresh process can verify the grant without requiring a restart.
    private var screenRequested = false
    public var restartNeeded: Bool { screenRequested && screen }
    public private(set) var screen = false
    public private(set) var mic: Mic
    public private(set) var accessibility: Bool
    public init(mic: Mic = .notAsked, accessibility: Bool = false, mode: Mode = .dictation) {
        self.mode = mode
        self.mic = mic
        self.accessibility = accessibility
    }

    public var required: [PrivacyPage] {
        mode == .computer ? [.accessibility, .screenRecording] : [.microphone, .accessibility]
    }

    public func allowed(_ page: PrivacyPage) -> Bool {
        switch page {
        case .accessibility: accessibility
        case .microphone: mic == .allowed
        case .screenRecording: screen && !restartNeeded
        }
    }

    public var missing: PrivacyPage? { required.first { !allowed($0) } }

    public mutating func select(_ next: Mode) {
        justCompleted = false
        mode = next
        pending = nil
    }

    public mutating func request(_ page: PrivacyPage) {
        guard required.contains(page), !allowed(page) else { return }
        pending = page
        if page == .screenRecording { screenRequested = true }
    }

    /// The latest helper can change while a Screen Recording restart is outstanding.
    public func waiting(for page: PrivacyPage) -> Bool {
        if page == .screenRecording { return mode == .computer && screenRequested }
        return pending == page
    }

    public func offersReopen(for page: PrivacyPage) -> Bool {
        waiting(for: page) && page.takesDrag && (page.reopens || recovered != page)
    }

    /// A drop only tells us the drag was accepted. Only these live checks grant access.
    public mutating func refresh(mic: Mic, accessibility: Bool, screen: Bool) {
        self.mic = mic
        self.accessibility = accessibility
        self.screen = screen
        if missing != nil { justCompleted = false }
        if let pending, allowed(pending) {
            justCompleted = missing == nil
            self.pending = nil
        }
        if let recovered, allowed(recovered) { self.recovered = nil }
    }

    /// Save only the interrupted action on quit. Always re-read grants in the new process.
    private static let checkpointKey = "interruptedMacSetup"
    private enum Checkpoint: String { case paste, control, screen }

    public func saveOnQuit(in defaults: UserDefaults) {
        let checkpoint: Checkpoint
        if waiting(for: .screenRecording) {
            checkpoint = .screen
        } else if pending == .accessibility {
            checkpoint = mode == .dictation ? .paste : .control
        } else {
            return
        }
        defaults.set(checkpoint.rawValue, forKey: Self.checkpointKey)
    }

    public static func resume(in defaults: UserDefaults) -> Setup? {
        defer { defaults.removeObject(forKey: checkpointKey) }
        let legacy = takeResume(in: defaults)
        guard
            let checkpoint = defaults.string(forKey: checkpointKey).flatMap(Checkpoint.init(rawValue:))
                ?? (legacy ? .paste : nil)
        else { return nil }
        var setup = Setup(mode: checkpoint == .paste ? .dictation : .computer)
        setup.recovered = checkpoint == .screen ? .screenRecording : .accessibility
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
        case welcome, macPractice, microphone, accessibility, providers, practice, draft, result, confirm, finish,
            goodbye
    }

    public var nextPermission: Page {
        if mode == .computer { return .macPractice }
        switch missing {
        case .microphone: return .microphone
        case .accessibility: return .accessibility
        case .screenRecording: return .welcome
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
