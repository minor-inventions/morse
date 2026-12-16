import MorseOverlay
import MorseVoice

/// Cuts a streamed answer into sentences to speak, each with the marks that go with it.
/// Marks come out of
/// the text first (`MarkParser`), so no sentence ever holds markup. A mark belongs to the
/// sentence of the first word written after it: the model puts each mark just before the
/// words it goes with. Marks after the last word join the sentence still being written,
/// or, if it was already sent to the voice, come out as an empty sentence, drawn after it.
/// Code blocks are taken out before anything else (`CodeFences`).
public struct MarkedSentences: Sendable {
    public struct Sentence: Sendable, Equatable {
        /// What the voice says. Empty only for marks left at the very end.
        public var text: String
        public var marks: [Mark]

        public init(_ text: String, marks: [Mark] = []) {
            self.text = text
            self.marks = marks
        }
    }

    private var fences = CodeFences()
    private var parser = MarkParser()
    private var cutter: Sentences
    /// Marks read, waiting for the next word.
    private var waiting: [Mark] = []
    /// Marks for the sentence being written now.
    private var current: [Mark] = []

    /// `firstClause`: the first piece may end at a clause break (`Sentences`).
    public init(firstClause: Bool = false) {
        cutter = Sentences(firstClause: firstClause)
    }

    /// Marks that weren't valid and were dropped, for the logs.
    public var dropped: Int { parser.dropped }

    /// More of the answer. Returns the sentences it finished.
    public mutating func add(_ chunk: String) -> [Sentence] {
        take(parser.add(fences.add(chunk)))
    }

    /// The answer is over: what's left.
    public mutating func finish() -> [Sentence] {
        var done = take(parser.add(fences.finish()))
        done += take(parser.finish())
        current += waiting
        waiting = []
        if let rest = cutter.finish() {
            done.append(Sentence(Self.tidy(rest), marks: current))
        } else if !current.isEmpty {
            if done.isEmpty {
                done.append(Sentence("", marks: current))
            } else {
                done[done.count - 1].marks += current
            }
        }
        current = []
        return done
    }

    private mutating func take(_ pieces: [MarkParser.Piece]) -> [Sentence] {
        var done: [Sentence] = []
        for piece in pieces {
            switch piece {
            case .mark(let mark): waiting.append(mark)
            case .text(let text):
                // One character at a time, so each finished sentence takes exactly the
                // marks written before its last word.
                for character in text {
                    for sentence in cutter.add(String(character)) {
                        done.append(Sentence(Self.tidy(sentence), marks: current))
                        current = []
                    }
                    if character.isLetter || character.isNumber {
                        current += waiting
                        waiting = []
                    }
                }
            }
        }
        return done
    }

    /// Where a mark came out: "here ." → "here.", and double spaces.
    static func tidy(_ sentence: String) -> String {
        sentence.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: #" ([,.;:!?])"#, with: "$1", options: .regularExpression)
    }
}
