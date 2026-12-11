import Foundation
import MorseCore
import MorseModels
import MorseOverlay

/// One spoken conversation with the assistant
/// (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md), from the wake or the
/// key to its end: each question and what the user heard of its answer, the board and page
/// left up, and how loud the user was. In memory only: never written to disk or logged (logs
/// get counts). Local history (ADR 0013, 0026) keeps working on its own.
public struct Conversation: Identifiable, Sendable {
    /// How many earlier exchanges go to the brain, newest first: Savi's pick, call 4.
    public static let sent = 6
    /// About how many tokens of history go, at most (call 4); whole exchanges are dropped.
    public static let tokens = 3_000
    /// A cap on memory, not something the user should meet.
    public static let longest = 20
    /// Quiet this long and it's over.
    public static let idle = 300.0

    /// Why it ended. Counted in the logs, never with what was said.
    public enum End: String, Sendable, Equatable {
        case windowPassed, closer, passed, frontApp, dictation, escape, idle, full, failed
    }

    public let id = UUID()
    /// Every exchange so far, oldest first, up to `longest`.
    public private(set) var exchanges: [Exchange] = []
    /// The board the last answer left up, for the next to add to.
    public var board: Visual.Builder?
    /// A page from an earlier answer is up.
    public var page = false
    /// How loud the user's last turn was at the mic (`FollowUp`).
    public var userLevel: Float?
    /// The text of the last screen sent, to send "unchanged" instead of it again.
    private var lastScreen: String?
    public private(set) var active: Double

    public init(at time: Double) { active = time }

    /// The earlier exchanges sent with the next question: the newest `sent`, then fewer
    /// until they're under `tokens`. Whole exchanges, oldest dropped first, so what's sent
    /// stays the same from turn to turn and the provider's cache keeps it.
    public var history: [Exchange] {
        var kept = Array(exchanges.suffix(Self.sent))
        while kept.count > 1, kept.reduce(0, { $0 + Self.tokens($1) }) > Self.tokens { kept.removeFirst() }
        if let only = kept.first, Self.tokens(only) > Self.tokens { return [] }
        return kept
    }

    /// The next question, with the history. The screen goes only with the newest question;
    /// when its text is what was sent last turn, the brain is told it hasn't changed instead
    /// of getting it again, picture and all (`Question.screenUnchanged`).
    public mutating func question(_ text: String, screen: Screen?, capabilities: Capabilities) -> Question {
        var question = Question(text: text, screen: screen, capabilities: capabilities)
        question.history = history
        if let screen {
            question.screenUnchanged = screen.described == lastScreen
            lastScreen = screen.described
        }
        return question
    }

    /// Keeps what was heard and left up, even after interruption, if this is still its conversation.
    public mutating func add(_ question: String, _ answer: AssistantTurn.Answer, at time: Double, from owner: ID) {
        guard id == owner else { return }
        active = time
        if let board = answer.board { self.board = board }
        if answer.canvas { page = true }
        guard !answer.passed else { return }
        var heard = answer.heard
        if answer.stopped { heard = heard.isEmpty ? "(interrupted)" : heard + " (interrupted)" }
        guard !heard.isEmpty else { return }
        exchanges.append(Exchange(question: question, answer: heard))
        if exchanges.count > Self.longest { exchanges.removeFirst(exchanges.count - Self.longest) }
    }

    /// Whether it's over on its own: idle too long, or as long as it may be.
    public func over(at time: Double) -> End? {
        if time - active >= Self.idle { return .idle }
        if exchanges.count >= Self.longest { return .full }
        return nil
    }

    /// About a token per four characters, as providers count English.
    static func tokens(_ exchange: Exchange) -> Int { (exchange.question.count + exchange.answer.count + 3) / 4 }
}
