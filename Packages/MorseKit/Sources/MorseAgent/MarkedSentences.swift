import MorseOverlay
import MorseVoice

/// Cuts a streamed answer into sentences to speak, each with the marks that go with it
/// (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md). Marks come out of
/// the text first (`MarkParser`), so no sentence ever holds markup. A mark belongs to the
/// sentence of the first word written after it: the model puts each mark just before the
/// words it goes with. Marks after the last word join the sentence still being written,
/// or, if it was already sent to the voice, come out as an empty sentence, drawn after it.
/// Board tags (ADR 0036) go with sentences by the same rule. Code blocks are the canvas's page:
/// taken out first (`PageSplitter`), never spoken, and handed over at once (`takePage`), as is
/// the canvas's title the moment its tag is read (`takeCanvas`).
public struct MarkedSentences: Sendable {
    public struct Sentence: Sendable, Equatable {
        /// What the voice says. Empty only for marks left at the very end.
        public var text: String
        public var marks: [Mark]
        /// The board tags written before its first word (`Visual`).
        public var visuals: [Visual.Tag]

        public init(_ text: String, marks: [Mark] = [], visuals: [Visual.Tag] = []) {
            self.text = text
            self.marks = marks
            self.visuals = visuals
        }

        var drawsNothing: Bool { marks.isEmpty && visuals.isEmpty }
    }

    /// Knows the tags of every registered show capability (ADR 0038).
    public private(set) var cues: Set<GuidanceCue> = []
    private var parser = MarkParser(read: ShowCapabilities.read)
    private var splitter = PageSplitter()
    /// Page read since the last `takePage`.
    private var page = ""
    /// A canvas tag read since the last `takeCanvas`: its title.
    private var canvas: String?
    private var cutter: Sentences
    /// Marks and board tags read, waiting for the next word.
    private var waiting = Sentence("")
    /// Marks and board tags for the sentence being written now.
    private var current = Sentence("")

    /// `firstClause`: the first piece may end at a clause break (`Sentences`).
    public init(firstClause: Bool = false) {
        cutter = Sentences(firstClause: firstClause)
    }

    /// Marks that weren't valid and were dropped, for the logs.
    public var dropped: Int { parser.dropped }

    /// More of the answer. Returns the sentences it finished.
    public mutating func add(_ chunk: String) -> [Sentence] {
        var done: [Sentence] = []
        for piece in splitter.add(chunk) {
            switch piece {
            case .text(let text): done += take(parser.add(text))
            case .page(let part): page += part
            }
        }
        return done
    }

    /// The page written since last asked, for the canvas.
    public mutating func takePage() -> String {
        defer { page = "" }
        return page
    }

    /// The canvas's title, once, as soon as its tag is read.
    public mutating func takeCanvas() -> String? {
        defer { canvas = nil }
        return canvas
    }

    /// The answer is over: what's left.
    public mutating func finish() -> [Sentence] {
        var done: [Sentence] = []
        for piece in splitter.finish() {
            switch piece {
            case .text(let text): done += take(parser.add(text))
            case .page(let part): page += part
            }
        }
        done += take(parser.finish())
        join(&current, waiting)
        waiting = Sentence("")
        if let rest = cutter.finish() {
            done.append(Sentence(Self.tidy(rest), marks: current.marks, visuals: current.visuals))
        } else if !current.drawsNothing {
            if done.isEmpty {
                done.append(current)
            } else {
                join(&done[done.count - 1], current)
            }
        }
        current = Sentence("")
        return done
    }

    private func join(_ sentence: inout Sentence, _ more: Sentence) {
        sentence.marks += more.marks
        sentence.visuals += more.visuals
    }

    private mutating func take(_ pieces: [MarkParser.Piece]) -> [Sentence] {
        var done: [Sentence] = []
        for piece in pieces {
            switch piece {
            case .cue(let cue): cues.insert(cue)
            case .mark(let mark): waiting.marks.append(mark)
            case .visual(let tag):
                if case .canvas(let title) = tag, canvas == nil { canvas = title }
                waiting.visuals.append(tag)
            case .text(let text):
                // One character at a time, so each finished sentence takes exactly the
                // marks written before its last word.
                for character in text {
                    for sentence in cutter.add(String(character)) {
                        done.append(Sentence(Self.tidy(sentence), marks: current.marks, visuals: current.visuals))
                        current = Sentence("")
                    }
                    if character.isLetter || character.isNumber {
                        join(&current, waiting)
                        waiting = Sentence("")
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
