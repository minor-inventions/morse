import CoreGraphics
import Foundation
import MorseCore
import MorseDictation
import MorseSpeech

/// The pill at the bottom center of the screen: what it shows and where it sits.
/// Plain values, so the app's panel only draws what this decides.
public enum Pill: Equatable, Sendable {
    /// The faint mark. Click to start hands-free.
    case idle
    /// The key is held: the live voice level.
    case listening
    /// Tapped on: the live voice level until it's tapped off.
    case handsFree
    /// Between letting go and the paste.
    case working
    /// Still working after a while, waiting on the cleanup model (its name).
    case cleaning(String)
    /// Idle, but the front app (named, if known) has Secure Keyboard Entry on, so the
    /// dictation key can't reach Morse. Clicking still works.
    case locked(String?)
    /// What went wrong, with its one fix. Stays until dismissed, fixed, or the next dictation.
    case problem(Problem)
    /// Ordinary speech only, for a short, noninteractive clipboard confirmation.
    case copied(String, revision: Bool = false)
    /// First run, once ready: which key to hold (its name), until the first dictation.
    case hint(String)
    /// The speech model is downloading, or being made ready: after the download, or when
    /// macOS compiles it again (after a macOS update, or once it cleared its caches).
    case download(Download)
    /// Clicked with the assistant on: the pill opens into a card to type (or dictate) a
    /// request, with the chat above it.
    case chat(Compose)
    /// The assistant at work (the do-it key), in the same pill: what it hears, does and says,
    /// and the step it's about to take.
    case assistant(Assist)
    /// Meeting notes: the offer, the recording while a call goes on, and the notes once they're written.
    case meeting(Meet)

    /// What the card's dictation is doing: ⌥Space writes into the card while it's open.
    public enum Compose: Equatable, Sendable { case ready, listening, working }

    /// What the assistant's session shows. MorseShell decides it from the session.
    public enum Assist: Equatable, Sendable {
        /// The key is held: what's been heard so far, "" before the first words.
        case listening(String)
        /// What it's doing now, as one line: "Opening mail.google.com".
        case working(String)
        /// A step and the assistant’s text.
        case saying(step: String, words: String)
        /// The action button counts down in the pill or the chat.
        case confirming(label: String, remaining: Int)
        /// It ended: how, and the words for it.
        case ended(Ending, String)

        public enum Ending: Sendable { case done, failed, stopped }
    }

    public enum Download: Equatable, Sendable {
        /// 0...1 of the whole first-time setup.
        case downloading(Double)
        case preparing

        public var message: String {
            switch self {
            case .downloading(let fraction): "Downloading the speech model · \(Int(fraction * 100))%"
            case .preparing: "Preparing the speech model"
            }
        }
    }

    /// What the app is doing, in the app's own terms.
    public enum Phase: Sendable { case loading, idle, listening, working, problem }

    /// `blockedBy` is set while keys are blocked: the front app's name, or "" if unknown.
    /// `download` is set while the speech model downloads for the first time. `hint`
    /// is the key to hold, until the first dictation. `cleaningWith` is set once cleanup
    /// has been slow: the name of the model it waits on.
    public init(
        _ phase: Phase, handsFree: Bool, problem: Problem? = nil, download: Download? = nil, hint: String? = nil,
        blockedBy: String? = nil, cleaningWith: String? = nil, copied: String? = nil, revision: Bool = false,
        meeting: Meet? = nil
    ) {
        // It takes the place of Morse at rest. Anything he's doing for the user comes first.
        let idle = meeting.map(Pill.meeting) ?? blockedBy.map { Pill.locked($0.isEmpty ? nil : $0) } ?? .idle
        switch phase {
        case .listening: self = handsFree ? .handsFree : .listening
        case .working: self = cleaningWith.map(Pill.cleaning) ?? .working
        case .problem: self = problem.map(Pill.problem) ?? idle
        case .loading: self = download.map(Pill.download) ?? idle
        case .idle:
            if blockedBy == nil, let copied {
                self = .copied(copied, revision: revision)
                return
            }
            // The lock beats the hint: the key it names wouldn't work.
            if blockedBy == nil, meeting == nil, let hint { self = .hint(hint) } else { self = idle }
        }
    }

    /// What the first-run hint says.
    public static func hintMessage(key: String, tapKey: String = "") -> String {
        tapKey.isEmpty ? "Hold \(key) and talk" : "Tap \(tapKey) to talk · Tap again to finish"
    }

    /// What a slow cleanup says.
    public static func cleaningMessage(provider: String) -> String { "Cleaning up with \(provider)…" }

    /// What hovering the lock says.
    public static func lockMessage(app: String?, key: String) -> String {
        let who = app.map { "\($0) has Secure Keyboard Entry on" } ?? "Secure Keyboard Entry is on"
        return "\(who), so \(key) can't reach Morse."
    }

    /// Gap between the pill and the Dock, or the bottom edge when there's no Dock below.
    public static let aboveDock: CGFloat = 10
    public static let aboveEdge: CGFloat = 12

    /// Where a pill of `size` sits on a screen: centered in the space apps get, just
    /// above the Dock, or near the bottom edge when the Dock is hidden, on the side, or
    /// an app is full screen. AppKit coordinates (y grows upward).
    public static func frame(size: CGSize, screen: CGRect, visible: CGRect) -> CGRect {
        let dockBelow = visible.minY > screen.minY
        let y = dockBelow ? visible.minY + aboveDock : screen.minY + aboveEdge
        let x = (visible.midX - size.width / 2).rounded()
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// Room between the panel's bottom edge and the pill, for its shadow.
    public static let shadowRoom: CGFloat = 8

    /// Where the pill takes clicks inside its panel: the pill as drawn, and only in states
    /// with something to click (the idle line and the hint start talking, hands-free
    /// finishes, a problem has its fix and ✕, a countdown its two buttons, the card is
    /// typed in). The faint idle line counts as at least 100 by 30, so it's easy to hit.
    /// Everywhere else, clicks reach what's underneath.
    public static func clickArea(_ pill: Pill, panel: CGRect, drawn: CGSize, canReply: Bool = false) -> CGRect? {
        var size = drawn
        switch pill {
        case .idle, .locked: size = CGSize(width: max(drawn.width, 100), height: max(drawn.height, 30))
        // The card open: the whole panel, so a click beside it closes it.
        case .chat: return panel
        // The bottom pill has explicit controls. The notch keeps its own hit policy.
        case .listening, .working: break
        default: guard pill.takesClicks(canReply: canReply) else { return nil }
        }
        return CGRect(
            x: panel.midX - size.width / 2, y: panel.minY + shadowRoom, width: size.width, height: size.height)
    }

    /// The larger entry target makes the small mark easy to find. Never let the
    /// previous face's measurement reopen it while the label is shrinking.
    public static func idleContains(_ point: CGPoint, panel: CGRect, drawn: CGSize, expanded: Bool) -> Bool {
        guard expanded, drawn.width >= 100 else {
            return clickArea(.idle, panel: panel, drawn: .zero)?.contains(point) == true
        }
        let radius = drawn.height / 2
        let dx = max(0, abs(point.x - panel.midX) - (drawn.width / 2 - radius))
        let dy = point.y - (panel.minY + shadowRoom + radius)
        return dx * dx + dy * dy <= radius * radius
    }

    /// The mic is on and the bars follow it.
    public var hears: Bool {
        switch self {
        case .listening, .handsFree, .chat(.listening), .assistant(.listening): true
        default: false
        }
    }

    /// Whether there's something to click.
    public func takesClicks(canReply: Bool) -> Bool {
        switch self {
        // A request's ending opens the chat on click.
        case .idle, .locked, .handsFree, .problem, .hint, .chat, .assistant(.confirming),
            .assistant(.ended), .meeting:
            true
        case .assistant(.working), .assistant(.saying): canReply
        case .copied, .listening, .working, .cleaning, .download, .assistant(.listening): false
        }
    }

    /// Loudness (RMS) as 0...1 for the level bars, on a log scale so a soft voice
    /// still moves them: silence is 0, a loud voice (0.1 and up) is 1.
    public static func level(_ loudness: Float) -> Double {
        guard loudness > Audio.silence else { return 0 }
        let low = log10(Double(Audio.silence))
        let high = log10(0.1)
        return min(1, max(0, (log10(Double(loudness)) - low) / (high - low)))
    }
}

extension Pill.Download {
    /// The speech model downloading or being made ready, as the pill shows it: nil while a
    /// model already on the Mac opens as usual.
    public init?(loading: SpeechModels.Loading?) {
        switch loading?.stage {
        case .downloading: self = .downloading(loading?.progress ?? 0)
        case .preparing: self = .preparing
        case .opening, nil: return nil
        }
    }
}
