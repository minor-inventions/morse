/// One thing Home can teach. Each shows until the user has done it, or closed it.
public enum HomeTip: String, CaseIterable, Sendable {
    /// Ask about what's on your screen.
    case askScreen
    /// Morse spells your project's names; add others in Dictionary.
    case projectNames
}

/// The one tip Home shows, from what the user has done, and where it sits.
public struct HomeTips: Equatable, Sendable {
    /// Preferences keys: the closed tips' ids, and whether the user has ever asked.
    public static let closedKey = "closedTips"
    public static let askedKey = "askedOnce"

    /// Where the tip sits: never above the history.
    public enum Place: Equatable, Sendable {
        /// The foot of the last-7-days column.
        case column
        /// One quiet line after the first day of history, when the column is hidden.
        case afterFirstDay
        /// In the page that says nothing has been said yet.
        case empty
    }

    public let tip: HomeTip?

    /// - Parameters:
    ///   - closed: ids of tips the user closed.
    ///   - hasOwnWords: Dictionary has a word the user added.
    ///   - hasAsked: the user has asked the assistant something.
    ///   - canAsk: the assistant is on, has an Ask key and supports screen questions.
    public init(closed: Set<String>, hasOwnWords: Bool, hasAsked: Bool, canAsk: Bool) {
        let open = HomeTip.allCases.filter { !closed.contains($0.rawValue) }
        tip = open.first { tip in
            switch tip {
            case .askScreen: canAsk && !hasAsked
            case .projectNames: !hasOwnWords
            }
        }
    }

    /// Nil while searching or filtering, so a tip never sits among results.
    public static func place(hasEntries: Bool, columnShown: Bool, searching: Bool) -> Place? {
        guard hasEntries else { return .empty }
        if searching { return nil }
        return columnShown ? .column : .afterFirstDay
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
