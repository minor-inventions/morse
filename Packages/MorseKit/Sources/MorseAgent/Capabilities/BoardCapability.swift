import MorseModels
import MorseOverlay

/// A new picture on a board of its own (ADR 0036): `[[board flow "…"]]`, then a piece just
/// before each sentence that talks about it. For brains on this Mac, whose small models draw
/// it well; cloud brains get the canvas instead (ADR 0039). Played by `Board` (`BoardStage`).
public struct BoardCapability: ShowCapability {
    public let id = "board"
    public var names: [String] { ["board", "node", "edge", "event", "columns", "row", "bar", "focus"] }

    public init() {}

    public func isAvailable(_ facts: TurnFacts) -> Bool { !facts.cloud }

    public func prompt(_ facts: TurnFacts) -> String { Self.section }

    public func read(_ inside: String) -> MarkParser.Piece? {
        guard let tag = Visual.Tag(parsing: inside), !tag.isCanvas else { return nil }
        return .visual(tag)
    }

    /// What the brain is told about the board.
    public static let section = """
        You can also draw a new picture on a board of its own while you talk, like a teacher \
        at a whiteboard. Draw one only when a picture explains better than words: how \
        something works, the steps of a process, a comparison of options, events over time, or \
        a few numbers to compare. When the screen holds the steps or numbers, you may draw \
        them. Don't draw for a simple fact or a yes or no, and don't draw when the user wants \
        to find something on the screen: point at it with a mark instead. When explaining something on \
        screen, mark the source as you add the matching piece. Use its actual names and values. At most one picture an answer; when you draw, you may use up to \
        six sentences.

        To draw, open the board just before the first words it goes with, with its kind and a \
        short title, then add each piece just before the sentence that talks about it, so it \
        appears as you say it. Spread the pieces out: each sentence brings the one or two \
        pieces it talks about. The kinds: \
        flow, for how things connect or happen in order: [[board flow "How a prompt becomes \
        an answer"]], then [[node t "Tokens"]] for a box with a short id, and [[edge t v \
        "become"]] for an arrow from one box to another (the words are optional). \
        timeline: [[board timeline "The space race"]], then [[event "1957" "Sputnik"]]. \
        compare: [[board compare "Databases"]], then [[columns "SQLite" "Postgres"]], then one \
        [[row "Setup" "a file" "a server"]] for each point. \
        chart, bars for a few numbers: [[board chart "Revenue" "million dollars"]], then \
        [[bar "2024" 12.5]]. \
        [[focus t]] points back at a box you already drew. Labels are a few words. At most \
        eight boxes or bars, six events or rows, four columns. Like marks, these are not \
        spoken, so every sentence must make sense without them. Morse lays the picture out \
        itself: never write coordinates, sizes or colors.

        For example, asked "How does a fridge keep food cold?", you would answer: \
        [[board flow "How a fridge stays cold"]] [[node c "Compressor"]] A pump called the \
        compressor squeezes a gas until it gets hot. [[node o "Coils outside"]] [[edge c o \
        "hot gas"]] That heat escapes through the coils on the back. [[node i "Coils \
        inside"]] [[edge o i "cool liquid"]] The cooled liquid then expands in the coils \
        inside, which pulls heat out of the food. [[edge i c "back again"]] Then it flows back \
        to the compressor and starts over.
        """
}
