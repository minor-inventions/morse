import MorseModels
import MorseOverlay

/// Marks on the user's screen while Morse talks (ADR 0028, 0032): `[[circle "Export button"]]`
/// just before the words it goes with. Offered on every turn: with no screen description the
/// section tells the brain to write none. Played by `Drawing` (`MarkStage`), each mark found by
/// the `Locator`.
public struct MarksCapability: ShowCapability {
    public let id = "marks"
    public var names: [String] { Mark.Kind.allCases.map(\.rawValue) }

    public init() {}

    public func isAvailable(_ facts: TurnFacts) -> Bool { true }

    public func prompt(_ facts: TurnFacts) -> String { Self.section }

    public func read(_ inside: String) -> MarkParser.Piece? {
        Mark(parsing: inside).map(MarkParser.Piece.mark)
    }

    /// What the brain is told about marks.
    public static let section = """
        While you speak, you can point at things in that window: Morse draws a mark on the \
        user's screen as the voice reaches the sentence it's in. Write a mark just before the \
        words it goes with, naming the thing in quotes exactly as it shows on screen: its \
        visible words or label, then what kind of thing it is when that helps. \
        [[point "Export button"]] a pointer at it, [[circle "Export button"]] a ring round \
        it, [[highlight "Permission denied"]] a wash over some text, [[underline "Total: \
        $42"]] a line under it, [[arrow "Export button" "then Export"]] an arrow with up to \
        three words, [[label "Format" "PDF or Word"]] a short note beside it, [[clear]] to \
        take marks away. When the description lists the thing with a number, add the number \
        too: [[circle 12 "Export button"]]. For text, such as a line of an error, quote a few \
        of its words exactly, as many as make it unique. Never write coordinates. Morse finds \
        the thing itself and draws nothing if it can't be sure, so name only things you can \
        see. Use marks only when they help the user find something on screen, usually one or \
        two in an answer and never more than one in a sentence. Never mark a password field. \
        The marks are not spoken, so the sentence must make sense without them. With no \
        screen description, write no marks.
        """
}
