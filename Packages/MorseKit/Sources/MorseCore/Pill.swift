import CoreGraphics
import Foundation

/// The pill at the bottom center of the screen: what it shows and where it sits.
/// Plain values, so the app's panel only draws what this decides.
public enum Pill: Equatable, Sendable {
    /// A faint line. Clicks pass through it.
    case idle
    /// The key is held: the live voice level.
    case listening
    /// Tapped on: the live voice level until it's tapped off.
    case handsFree
    /// Between letting go and the paste.
    case working
    /// Still working after a while, waiting on the cleanup model (its name).
    case cleaning(String)
    /// The assistant has the question and what it saw, and waits for the model's first
    /// words (docs/adr/0025-morse-looks-at-the-screen-only-when-asked-access.md). Click to stop.
    case looking
    /// The assistant is speaking its answer. Click (or the key, or Esc) to stop.
    case answering
    /// After an answer, the follow-up window (ADR 0040): talk and it's the next question. The
    /// voice bars, dimmed; no sound.
    case followUp
    /// Idle, but the front app (named, if known) has Secure Keyboard Entry on, so the
    /// dictation key can't reach Morse. Clicking still works.
    case locked(String?)
    /// What went wrong, with its one fix. Stays until dismissed, fixed, or the next dictation.
    case problem(Problem)
    /// First run, once ready: which key to hold (its name), until the first dictation.
    case hint(String)
    /// First run: the speech model is downloading, or being made ready after it.
    case download(Download)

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
    public enum Phase: Sendable { case loading, idle, listening, working, problem, looking, answering, followUp }

    /// `blockedBy` is set while keys are blocked: the front app's name, or "" if unknown.
    /// `download` is set while the speech model downloads for the first time. `hint`
    /// is the key to hold, until the first dictation. `cleaningWith` is set once cleanup
    /// has been slow: the name of the model it waits on.
    public init(
        _ phase: Phase, handsFree: Bool, problem: Problem? = nil, download: Download? = nil, hint: String? = nil,
        blockedBy: String? = nil, cleaningWith: String? = nil
    ) {
        let idle = blockedBy.map { Pill.locked($0.isEmpty ? nil : $0) } ?? .idle
        switch phase {
        case .listening: self = handsFree ? .handsFree : .listening
        case .working: self = cleaningWith.map(Pill.cleaning) ?? .working
        case .looking: self = .looking
        case .answering: self = .answering
        case .followUp: self = .followUp
        case .problem: self = problem.map(Pill.problem) ?? idle
        case .loading: self = download.map(Pill.download) ?? idle
        case .idle:
            // The lock beats the hint: the key it names wouldn't work.
            if blockedBy == nil, let hint { self = .hint(hint) } else { self = idle }
        }
    }

    /// What the first-run hint says.
    public static func hintMessage(key: String) -> String { "Hold \(key) and talk" }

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

    /// Where the pill takes clicks inside its panel: the pill as drawn, and only in
    /// states with something to click (the idle line and the hint start talking, hands-free has a
    /// finish button, a problem has its fix and ✕, an answer has its stop button). The faint idle line counts as at
    /// least 100 by 30, so it's easy to hit. Everywhere else, clicks reach what's underneath.
    public static func clickArea(_ pill: Pill, panel: CGRect, drawn: CGSize) -> CGRect? {
        var size = drawn
        switch pill {
        case .idle, .locked: size = CGSize(width: max(drawn.width, 100), height: max(drawn.height, 30))
        case .handsFree, .problem, .hint, .looking, .answering: break
        case .listening, .working, .cleaning, .download, .followUp: return nil
        }
        return CGRect(
            x: panel.midX - size.width / 2, y: panel.minY + shadowRoom, width: size.width, height: size.height)
    }

    /// How long hands-free has been listening, as the pill shows it: 0:12, 2:05.
    public static func clock(_ seconds: Double) -> String {
        let whole = max(0, Int(seconds))
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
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
