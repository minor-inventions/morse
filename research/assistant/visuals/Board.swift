import Foundation

/// The visual spec for approach A, "board": a small catalog of picture kinds the brain fills
/// in with inline tags, one piece per sentence, and Morse lays out and draws
/// (docs/research/assistant-visuals.md). The lasting form is the `Visual` type proposed in
/// the ADR; this is the spike's copy.
struct Board {
    enum Kind: String, CaseIterable { case flow, timeline, compare, chart }

    enum Piece: Equatable {
        case node(id: String, label: String)
        case edge(from: String, to: String, label: String?)
        case event(when: String, what: String)
        case columns([String])
        case row(label: String, cells: [String])
        case bar(label: String, value: Double)
        case focus(id: String)

        var visible: Bool { if case .focus = self { false } else { true } }
    }

    var kind: Kind
    var title: String
    var unit: String?
    /// The pieces each sentence brings, by sentence index.
    var steps: [[Piece]]

    var pieces: [Piece] { steps.flatMap { $0 } }
}

/// What came of reading one answer's tags as a board.
struct BoardReading {
    var board: Board?
    /// Tags that were board pieces but couldn't be used: wrong kind for the board, an edge to
    /// a box that was never drawn, a bar that isn't a number, a piece before the board.
    var dropped = 0
    /// Tags that weren't board tags (marks, unknown words).
    var other = 0
    var marks = 0
    var problems: [String] = []

    /// Drawn: a board with at least two pieces to see.
    var ok: Bool { (board?.pieces.filter(\.visible).count ?? 0) >= 2 }

    init(_ answer: Answer) {
        var board: Board?
        var known = Set<String>()
        var hasColumns = false
        var columnCount = 0
        let markKinds = ["point", "circle", "highlight", "underline", "arrow", "label", "clear"]
        var steps: [[Board.Piece]] = Array(repeating: [], count: answer.sentences.count)
        let all: [(Int, Answer.Tag)] =
            answer.sentences.enumerated().flatMap { i, s in s.tags.map { (i, $0) } }
            + answer.trailing.map { (max(answer.sentences.count - 1, 0), $0) }
        if steps.isEmpty { steps = [[]] }
        // Edges may name a box drawn later in the same sentence: held to the sentence's end.
        var held: [(Int, Board.Piece)] = []
        func flush(upTo sentence: Int) {
            for (index, piece) in held where index <= sentence {
                if case .edge(let a, let b, _) = piece, known.contains(a), known.contains(b) {
                    steps[index].append(piece)
                } else {
                    dropped += 1
                    problems.append("edge to a box never drawn")
                }
            }
            held.removeAll { $0.0 <= sentence }
        }
        var lastSentence = 0
        for (sentence, tag) in all {
            if sentence != lastSentence { flush(upTo: lastSentence) }
            lastSentence = sentence
            let words = tokens(tag.body)
            guard let first = words.first, !first.quoted else {
                other += 1
                continue
            }
            let name = first.text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            let rest = Array(words.dropFirst())
            let quoted = rest.filter(\.quoted).map(\.text)
            let bare = rest.filter { !$0.quoted }.map(\.text)
            if markKinds.contains(name) {
                marks += 1
                continue
            }
            func drop(_ why: String) {
                dropped += 1
                problems.append(why)
            }
            if name == "board" {
                guard board == nil else { drop("a second board"); continue }
                guard let kindWord = bare.first, let kind = Board.Kind(rawValue: kindWord.lowercased()) else {
                    drop("unknown board kind \(bare.first ?? "")")
                    continue
                }
                board = Board(kind: kind, title: quoted.first ?? "", unit: quoted.dropFirst().first, steps: [])
                continue
            }
            let pieceNames = ["node", "edge", "event", "columns", "row", "bar", "focus"]
            guard pieceNames.contains(name) else {
                other += 1
                continue
            }
            guard let kind = board?.kind else {
                drop("\(name) before any board")
                continue
            }
            switch (name, kind) {
            case ("node", .flow):
                guard let id = bare.first, let label = quoted.first, !label.isEmpty else { drop("node without id or label"); continue }
                if known.contains(id) {
                    steps[sentence].append(.focus(id: id))
                } else {
                    known.insert(id)
                    steps[sentence].append(.node(id: id, label: label))
                }
            case ("edge", .flow):
                guard bare.count >= 2 else { drop("edge without two ids"); continue }
                held.append((sentence, .edge(from: bare[0], to: bare[1], label: quoted.first)))
            case ("focus", .flow):
                guard let id = bare.first, known.contains(id) else { drop("focus on a box never drawn"); continue }
                steps[sentence].append(.focus(id: id))
            case ("event", .timeline):
                guard quoted.count >= 2 || (quoted.count == 1 && !bare.isEmpty) else { drop("event needs a when and a what"); continue }
                let when = quoted.count >= 2 ? quoted[0] : bare[0]
                steps[sentence].append(.event(when: when, what: quoted.last!))
            case ("columns", .compare):
                guard !hasColumns, quoted.count >= 2 else { drop("columns twice or too few"); continue }
                hasColumns = true
                columnCount = quoted.count
                steps[sentence].append(.columns(quoted))
            case ("row", .compare):
                if !hasColumns, Answer.lenient, quoted.count >= 2 {
                    // Lenient: rows with no header make a table without one.
                    hasColumns = true
                    columnCount = quoted.count - 1
                }
                guard hasColumns, quoted.count >= 2 else { drop("row before columns, or empty"); continue }
                var cells = Array(quoted.dropFirst().prefix(columnCount))
                while cells.count < columnCount { cells.append("") }
                steps[sentence].append(.row(label: quoted[0], cells: cells))
            case ("bar", .chart):
                let number = (bare.first ?? quoted.dropFirst().first).flatMap {
                    Double($0.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "%", with: "")
                        .replacingOccurrences(of: "$", with: ""))
                }
                guard let label = quoted.first, let value = number, value.isFinite, value >= 0 else {
                    drop("bar without a label or a number")
                    continue
                }
                steps[sentence].append(.bar(label: label, value: value))
            default:
                drop("\(name) on a \(kind.rawValue) board")
            }
        }
        flush(upTo: Int.max)
        board?.steps = steps
        self.board = board
    }
}
