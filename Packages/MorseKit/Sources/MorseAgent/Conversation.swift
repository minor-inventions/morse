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

    /// Reserved before answering, so results can arrive in any order.
    public struct Turn: Sendable {
        public let conversationID: Conversation.ID
        fileprivate let number: Int
    }

    public let id = UUID()
    /// Every exchange so far, oldest first, up to `longest`.
    public var exchanges: [Exchange] { completed.map(\.exchange) }
    public var exchangeCount: Int { completed.count }
    private var completed: [(number: Int, exchange: Exchange)] = []
    private var lastTurn = 0
    /// The board the last answer left up, for the next to add to.
    public var board: Visual.Builder?
    private var boardTurn = 0
    /// A page from an earlier answer is up.
    public var page = false
    /// How loud the user's last turn was at the mic (`FollowUp`).
    public var userLevel: Float?
    /// Remember neither the window text nor the picture. A chart or video can change
    /// without changing a single Accessibility label.
    private struct ScreenKey: Equatable, Sendable {
        let description: Int
        let picture: Int?

        init(_ screen: Screen) {
            description = screen.described.hashValue
            // Data.hashValue can sample only a prefix. Feed every byte to the hasher.
            picture = screen.sentPicture?.withUnsafeBytes { bytes in
                var hasher = Hasher()
                hasher.combine(bytes: bytes)
                return hasher.finalize()
            }
        }
    }
    private var lastScreen: ScreenKey?
    public private(set) var active: Double

    public init(at time: Double) { active = time }

    public mutating func beginTurn() -> Turn {
        lastTurn += 1
        return Turn(conversationID: id, number: lastTurn)
    }

    /// The earlier exchanges sent with the next question: the newest `sent`, then fewer
    /// until they're under `tokens`. Whole exchanges, oldest dropped first, so what's sent
    /// stays the same from turn to turn and the provider's cache keeps it.
    public var history: [Exchange] {
        var kept = completed.suffix(Self.sent).map(\.exchange)
        while kept.count > 1, kept.reduce(0, { $0 + Self.tokens($1) }) > Self.tokens { kept.removeFirst() }
        if let only = kept.first, Self.tokens(only) > Self.tokens { return [] }
        return kept
    }

    /// The next question, with the history. The screen goes only with the newest question;
    /// only a match on both the description and the sent picture can skip it.
    public mutating func question(_ text: String, screen: Screen?, capabilities: Capabilities) -> Question {
        var question = Question(text: text, screen: screen, capabilities: capabilities)
        question.history = history
        let current = screen.map(ScreenKey.init)
        question.screenUnchanged = !question.history.isEmpty && current != nil && current == lastScreen
        lastScreen = current
        return question
    }

    /// Keeps what was heard and left up, even after interruption, if this is still its conversation.
    public mutating func add(_ question: String, _ answer: AssistantTurn.Answer, at time: Double, from turn: Turn) {
        guard id == turn.conversationID else { return }
        active = time
        // A carried copy from an answer that showed no pieces leaves the existing board alone.
        if let board = answer.board, answer.boardPieces > 0, turn.number > boardTurn {
            self.board = board
            boardTurn = turn.number
        }
        if answer.canvas { page = true }
        guard !answer.passed else { return }
        var heard = answer.heard
        if answer.stopped { heard = heard.isEmpty ? "(interrupted)" : heard + " (interrupted)" }
        guard !heard.isEmpty else { return }
        let exchange = Exchange(question: question, answer: heard)
        let index = completed.firstIndex { $0.number > turn.number } ?? completed.endIndex
        completed.insert((turn.number, exchange), at: index)
        if completed.count > Self.longest { completed.removeFirst() }
    }

    /// Whether it's over on its own: idle too long, or as long as it may be.
    public func over(at time: Double) -> End? {
        if time - active >= Self.idle { return .idle }
        if exchangeCount >= Self.longest { return .full }
        return nil
    }

    /// About a token per four characters, as providers count English.
    static func tokens(_ exchange: Exchange) -> Int { (exchange.question.count + exchange.answer.count + 3) / 4 }
}
