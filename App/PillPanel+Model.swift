import AppKit
import MorseAgentWaiting
import MorseMeetings
import MorseShell
import Observation

extension PillPanel {
    /// What the view draws. Changed only through `PillPanel`.
    @Observable final class Model {
        /// What's shown, whether the pointer is over it, and the moment after a paste.
        var stage = PillStage()
        /// How the last change moves (docs/design/pill-motion.md).
        var motion = Pill.Motion.of(.none, reduceMotion: false)
        var takeID: Int?
        var listeningSince = ContinuousClock.now
        @ObservationIgnored var discardTake: (Int) -> Void = { _ in }
        @ObservationIgnored var finishTake: (Int) -> Void = { _ in }
        /// Recent voice levels, 0...1, oldest first: seven bars.
        var levels = [Double](repeating: 0, count: 7)
        /// The key to name when hovering, like ⌥Space.
        var key = ""
        var holdKey: String?
        var faceSizes: [Pill.Face: CGSize] = [:]
        /// The pill's size as drawn, so only it takes clicks.
        @ObservationIgnored var drawn = CGSize.zero {
            // A new size after a state change: re-check whether the pointer is over it.
            didSet { drawnChanged() }
        }
        @ObservationIgnored var drawnChanged: () -> Void = {}
        @ObservationIgnored var click: () -> Void = {}
        @ObservationIgnored var fix: () -> Void = {}
        @ObservationIgnored var dismiss: () -> Void = {}
        @ObservationIgnored weak var meetingNotes: Meetings?
        @ObservationIgnored var focusQuickNote = false
        var canShowQuickNote: Bool {
            guard let meet = stage.meet, case .recording = meet.state else { return false }
            return !meet.stopping && meet.panel != .speaking
        }
        /// A meeting's button.
        @ObservationIgnored var meet: (Pill.MeetAction) -> Void = { _ in }
        var recordsMeeting = false
        /// A meeting is recorded while the pill shows something else.
        var recordsBehind: Bool { recordsMeeting && stage.meet == nil }
        var reduceOverride: Bool?
        /// Morse at rest beside the camera: where its eyes look, and whether it's asleep. The eyes
        /// take it from `idleEyes`, past SwiftUI, so a pointer move redraws no view; views watch
        /// only `idleSleep`, which changes when Morse falls asleep or wakes.
        @ObservationIgnored var idle = IdleMorse() {
            didSet {
                // Only `PillPanel` changes it, on the main thread.
                let (feed, idle) = (idleEyes, idle)
                MainActor.assumeIsolated { feed.show(idle) }
                // Only Reduce Motion draws the lid in SwiftUI. Publishing the animated lid
                // would redraw the whole notch on every pointer movement after 11 pm.
                let sleep = IdleSleep(
                    asleep: idle.asleep, reduceMotion: idle.reduceMotion, lid: idle.reduceMotion ? idle.look.lid : 0,
                    agents: idle.agents)
                if sleep != idleSleep { idleSleep = sleep }
            }
        }
        @ObservationIgnored let idleEyes = IdleEyes.Feed()
        private(set) var idleSleep = IdleSleep()
        /// Coding-agent sessions waiting for you, as the hover list shows them, first what a click
        /// opens (`Waiting.rows`), and how many more there are. Empty: nothing waits.
        var agents: [Waiting.Row] = []
        var moreAgents = 0
        var agentsSpoken = ""
        var waiting: Bool { !agents.isEmpty }
        /// It shows in the notch rather than in the bottom pill. Only that one draws.
        var atTop = false
    }
}

/// What the idle face's head draws from `IdleMorse`: asleep it sinks and dims.
struct IdleSleep: Equatable {
    var asleep = false
    var reduceMotion = false
    /// How much of each eye the lid covers late at night. Drawn by the face only with Reduce
    /// Motion; otherwise by `IdleEyes`.
    var lid: CGFloat = 0
    /// A coding agent waits: the orange dot, and the glance the bottom pill's sleeping face
    /// plays by opening its eyes. The notch's eyes take theirs from `IdleEyes`.
    var agents = IdleMorse.Agents()
}
