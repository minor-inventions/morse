/// One thing Home can teach. Each shows until the user has done it, or closed it.
public enum HomeTip: String, CaseIterable, Sendable {
    /// Under the top line: Morse spells your project's names; add others in Dictionary.
    case projectNames
    /// Home's right column: ask about what's on your screen.
    case askScreen
}

/// Which tip and which "Try this" Home shows, from what the user has done.
public struct HomeTips: Equatable, Sendable {
    /// Preferences keys: the closed tips' ids, and whether the user has ever asked.
    public static let closedKey = "closedTips"
    public static let askedKey = "askedOnce"

    public let tip: HomeTip?
    public let tryThis: HomeTip?

    /// - Parameters:
    ///   - closed: ids of tips the user closed.
    ///   - hasOwnWords: Dictionary has a word the user added.
    ///   - hasAsked: the user has asked the assistant something.
    ///   - canAsk: the assistant is on and has a key to ask with.
    public init(closed: Set<String>, hasOwnWords: Bool, hasAsked: Bool, canAsk: Bool) {
        tip = closed.contains(HomeTip.projectNames.rawValue) || hasOwnWords ? nil : .projectNames
        tryThis = canAsk && !hasAsked ? .askScreen : nil
    }

    /// Closed ids as saved in preferences: one line, comma-separated.
    public static func closed(from line: String) -> Set<String> {
        Set(line.split(separator: ",").map(String.init))
    }

    /// The saved line with `tip` closed too, in a stable order.
    public static func save(closing tip: HomeTip, in line: String) -> String {
        closed(from: line).union([tip.rawValue]).sorted().joined(separator: ",")
    }
}
