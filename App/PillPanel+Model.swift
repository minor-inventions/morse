import AppKit
import MorseAgentWaiting
import MorseDo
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
        @ObservationIgnored var cancel: () -> Void = {}
        @ObservationIgnored var now: () -> Void = {}
        /// A meeting's button.
        @ObservationIgnored var meet: (Pill.MeetAction) -> Void = { _ in }
        var recordsMeeting = false
        /// A meeting is recorded while the pill shows something else.
        var recordsBehind: Bool { recordsMeeting && stage.meet == nil }
        /// The pointer in the window that shows, from its bottom left, and that window's height.
        @ObservationIgnored var pointerInWindow: () -> (CGPoint, height: CGFloat) = { (.zero, 0) }
        @ObservationIgnored var replacingTyping = false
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
        /// The notch's card as tall as what's in it, and how much of that is the conversation.
        var cardHeight: CGFloat = 0 {
            didSet { drawnChanged() }
        }
        @ObservationIgnored var transcriptHeight: CGFloat = 0
        /// Clicking the idle pill opens the chat, rather than starting dictation.
        var opensChat = false
        /// The chat above the card, oldest first.
        var chat: [Chat.Turn] = []
        var canvas: VisualPanel?
        var expansion = Chat.Expansion()
        var canExpand: Bool {
            if case .assistant(.confirming) = chatPill { return false }
            return chat.last?.driving != true
        }
        @ObservationIgnored var typingAreas: [CGRect] = [] {
            didSet { drawnChanged() }
        }
        /// The chat shows: the card is open, or a request sent from it runs.
        var showsChat: Bool {
            get { chatOrigin != nil }
            set { chatOrigin = newValue ? stage : nil }
        }
        /// Keep the hover tint and material when the field takes focus.
        private(set) var chatOrigin: PillStage?
        /// What's written in the card.
        var recovery: Chat.Recovery? {
            didSet { if recovery != oldValue { recoveryNotice = nil } }
        }
        var continuing = false
        var memoryNote: Chat.MemoryNote?
        @ObservationIgnored var undoMemory: (Chat.MemoryNote) -> Void = { _ in }
        /// Nothing said in this chat is saved.
        var isPrivate = false
        @ObservationIgnored var togglePrivate: () -> Void = {}
        var recoveryNotice: String?
        var revisionDraft: Chat.RevisionDraft?
        @ObservationIgnored var recover: (Chat.Recovery) -> Void = { _ in }
        func cancelRevision() {
            guard let revisionDraft else { return }
            editor = revisionDraft.saved
            self.revisionDraft = nil
        }
        var editor = Chat.Draft()
        @ObservationIgnored var revealCaret: () -> Void = {}
        var composerGrowth: CGFloat = 0
        var sendReview: SendReview?
        var hearingReview = false
        @ObservationIgnored var decideSend: (UUID, Bool) -> Void = { _, _ in }
        var replyTo: UUID?
        var stopControl: Chat.Stop?
        var visualStopNotice: String?
        @ObservationIgnored var stopTask: (UUID) -> Void = { _ in }
        var progress: Pill?
        var chatPill: Pill { progress ?? stage.pill }
        /// The card's field shows.
        var composing: Bool { if case .chat = stage.pill { true } else { false } }
        /// Answers take a click only while the card waits for a request: never mid-dictation, and
        /// not over words written in the field, which a click would throw away.
        var answering: Bool {
            stage.pill == .chat(.ready) && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        var draft: String {
            get { editor.text }
            set { editor.edit(newValue, during: replyTo) }
        }
        /// The dictation key, named in the mic's tooltip.
        var dictationKey = ""
        @ObservationIgnored var send: (String) -> Void = { _ in }
        /// One of a question's answers, clicked.
        @ObservationIgnored var answer: (String) -> Void = { _ in }
        @ObservationIgnored var close: () -> Void = {}
        @ObservationIgnored var clearChat: () -> Void = {}
        /// The card's mic: dictation into the card, hands-free.
        @ObservationIgnored var dictate: () -> Void = {}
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
