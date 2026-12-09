import AppKit
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseModels
@testable import MorseOverlay

/// The board's tags, checked as the model writes them (docs/adr/0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md).
@Suite struct VisualTagTests {
    @Test("Every board tag is read, leniently where models slip")
    func tags() {
        #expect(
            Visual.Tag(parsing: #"board flow "How a fridge stays cold""#)
                == .board(.flow, title: "How a fridge stays cold", unit: nil))
        #expect(
            Visual.Tag(parsing: #"board chart "Revenue" "million dollars""#)
                == .board(.chart, title: "Revenue", unit: "million dollars"))
        #expect(Visual.Tag(parsing: #"node: c “Compressor”"#) == .node(id: "c", label: "Compressor"))
        #expect(Visual.Tag(parsing: #"edge c o "hot gas""#) == .edge(from: "c", to: "o", label: "hot gas"))
        #expect(Visual.Tag(parsing: "edge c o") == .edge(from: "c", to: "o", label: nil))
        #expect(Visual.Tag(parsing: #"event "1957" "Sputnik""#) == .event(when: "1957", what: "Sputnik"))
        #expect(Visual.Tag(parsing: #"event 1969 "Apollo 11""#) == .event(when: "1969", what: "Apollo 11"))
        #expect(Visual.Tag(parsing: #"columns "SQLite" "Postgres""#) == .columns(["SQLite", "Postgres"]))
        #expect(
            Visual.Tag(parsing: #"row "Setup" "a file" "a server""#)
                == .row(label: "Setup", cells: ["a file", "a server"]))
        #expect(Visual.Tag(parsing: #"bar "Q3" $1,500"#) == .bar(label: "Q3", value: 1500))
        #expect(Visual.Tag(parsing: #"bar "Q3" "18%""#) == .bar(label: "Q3", value: 18))
        #expect(Visual.Tag(parsing: "focus c") == .focus(id: "c"))
    }

    @Test(
        "Malformed board tags aren't read",
        arguments: [
            "board pie \"x\"", "board \"x\"", "node c", "node \"Compressor\"", "edge c", "edge c o p",
            "event \"1957\"", "columns \"one\"", "row \"only\"", "bar \"Q3\"", "bar \"Q3\" lots", "bar \"Q3\" -4",
            "focus", "node c \"\"", "circle 3",
        ])
    func malformed(_ body: String) {
        #expect(Visual.Tag(parsing: body) == nil)
    }

    @Test("Long labels are cut, and line breaks folded")
    func long() {
        let tag = Visual.Tag(parsing: "node a \"\(String(repeating: "word ", count: 20))\"")
        guard case .node(_, let label) = tag else {
            Issue.record("not read")
            return
        }
        #expect(label.count == Visual.longestLabel && label.hasSuffix("…"))
    }
}

/// Which pieces make it onto the board.
@Suite struct VisualBuilderTests {
    @Test("Pieces fit the board they're on; the rest are dropped and counted")
    func fits() {
        var builder = Visual.Builder()
        #expect(builder.add([.node(id: "a", label: "A")]) == nil)  // before any board
        #expect(builder.dropped == 1)
        let first = builder.add([.board(.flow, title: "T", unit: nil), .node(id: "a", label: "A")])
        #expect(first == Visual.Step(kind: .flow, title: "T", pieces: [.node(id: "a", label: "A")]))
        // An edge may name a box written after it in the same sentence; not one never drawn.
        let second = builder.add([
            .edge(from: "a", to: "b", label: "x"), .node(id: "b", label: "B"), .edge(from: "b", to: "z", label: nil),
        ])
        #expect(second?.pieces == [.node(id: "b", label: "B"), .edge(from: "a", to: "b", label: "x")])
        // A second board, a row on a flow: dropped. A box drawn again is a focus.
        let third = builder.add([
            .board(.chart, title: "", unit: nil), .row(label: "r", cells: ["c"]), .node(id: "a", label: "A"),
        ])
        #expect(third?.pieces == [.focus(id: "a")])
        #expect(builder.dropped == 4)
    }

    @Test("At most eight boxes or bars, six events or rows")
    func most() {
        var builder = Visual.Builder()
        _ = builder.add([.board(.timeline, title: "", unit: nil)])
        let events = (0..<9).map { Visual.Tag.event(when: "\($0)", what: "e") }
        #expect(builder.add(events)?.pieces.count == 6)
        #expect(builder.dropped == 3)
    }

    @Test("Rows before columns make a table without a header; cells pad or cut to the columns")
    func table() {
        var builder = Visual.Builder()
        _ = builder.add([.board(.compare, title: "", unit: nil)])
        #expect(
            builder.add([.row(label: "Setup", cells: ["a", "b"])])?.pieces == [.row(label: "Setup", cells: ["a", "b"])])
        #expect(
            builder.add([.row(label: "Data", cells: ["x", "y", "z"])])?.pieces == [
                .row(label: "Data", cells: ["x", "y"])
            ])
        #expect(builder.add([.columns(["one", "two"])]) == nil)  // too late
    }
}

/// Board tags come out of the spoken stream and go with their sentence, like marks.
@Suite struct BoardSentencesTests {
    @Test(
        "Tags go with the sentence of the first word after them, and are never spoken; tags after the last word come out on their own"
    )
    func sentences() {
        var cutter = MarkedSentences()
        let answer =
            #"[[board flow "Fridge"]] [[node c "Compressor"]] A pump squeezes gas. [[node o "Coils"]] [[edge c o]] The heat escapes. [[focus c]]"#
        let sentences = cutter.add(answer) + cutter.finish()
        #expect(sentences.map(\.text) == ["A pump squeezes gas.", "The heat escapes.", ""])
        #expect(
            sentences[0].visuals == [.board(.flow, title: "Fridge", unit: nil), .node(id: "c", label: "Compressor")])
        #expect(sentences[1].visuals == [.node(id: "o", label: "Coils"), .edge(from: "c", to: "o", label: nil)])
        #expect(sentences[2].visuals == [.focus(id: "c")])
        #expect(cutter.dropped == 0)
    }
}

/// Records what the board stage told it.
@MainActor
final class FakeBoardCanvas: BoardCanvas {
    enum Call: Equatable {
        case show(steps: Int)
        case fade, clear
    }
    var calls: [Call] = []
    func show(_ layout: BoardLayout) { calls.append(.show(steps: layout.steps)) }
    func fade() { calls.append(.fade) }
    func clear() { calls.append(.clear) }
}

/// When the board appears and goes.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct BoardStageTests {
    static func step(_ pieces: [Visual.Piece]) -> Visual.Step { Visual.Step(kind: .flow, title: "T", pieces: pieces) }

    @Test("It appears with its first piece, grows a step per sentence, and leaves 3 s after speaking")
    func lifecycle() async throws {
        #expect(BoardMotion.linger == .seconds(3))
        let canvas = FakeBoardCanvas()
        let stage = BoardStage(canvas: canvas, linger: .milliseconds(80))
        stage.show(Self.step([.focus(id: "a")]))  // nothing to see yet
        #expect(canvas.calls.isEmpty)
        stage.show(Self.step([.node(id: "a", label: "A")]))
        stage.show(Self.step([.node(id: "b", label: "B"), .edge(from: "a", to: "b", label: nil)]))
        stage.finish()
        try await Task.sleep(for: .milliseconds(30))
        #expect(canvas.calls == [.show(steps: 1), .show(steps: 2)])
        try await Task.sleep(for: .milliseconds(150))
        #expect(canvas.calls.last == .fade)
        #expect(stage.layout == nil)
    }

    @Test("Stopping clears at once, and the pending fade never fires")
    func stop() async throws {
        let canvas = FakeBoardCanvas()
        let stage = BoardStage(canvas: canvas, linger: .milliseconds(40))
        stage.show(Self.step([.node(id: "a", label: "A")]))
        stage.finish()
        stage.clear()
        try await Task.sleep(for: .milliseconds(100))
        #expect(canvas.calls == [.show(steps: 1), .clear])
    }
}

/// How it looks: the timings follow the marks' rules, and nothing is ever too small to read.
@MainActor
@Suite struct BoardLookTests {
    @Test("Under 300 ms, ease-out, from 96%, out quicker than in")
    func motion() {
        for timing in [
            BoardMotion.panelIn, BoardMotion.panelOut, BoardMotion.piece, BoardMotion.stroke, BoardMotion.view,
        ] {
            #expect(timing.duration <= 0.3)
        }
        #expect(BoardMotion.panelIn.curve == .easeOut && BoardMotion.piece.curve == .easeOut)
        #expect(BoardMotion.panelOut.duration < BoardMotion.panelIn.duration)
        #expect(BoardMotion.startScale == 0.96)
        #expect(BoardMotion.stagger * 2 + BoardMotion.stroke.duration < 0.6)
    }

    /// The fullest board of each kind, with long labels.
    static func fullest(_ kind: Visual.Kind) -> BoardLayout {
        var layout = BoardLayout(kind: kind, title: "A title")
        let label = "Two longer words"
        let n = Visual.most(kind)
        switch kind {
        case .flow:
            for i in 0..<n {
                layout.add(
                    [.node(id: "\(i)", label: label)]
                        + (i > 0 ? [.edge(from: "\(i - 1)", to: "\(i)", label: "next step")] : []))
            }
        case .timeline: for i in 0..<n { layout.add([.event(when: "19\(60 + i)", what: label)]) }
        case .compare:
            layout.add([.columns(Array(repeating: "Option", count: Visual.mostColumns))])
            for _ in 0..<n {
                layout.add([
                    .row(label: label, cells: Array(repeating: "a longer cell here", count: Visual.mostColumns))
                ])
            }
        case .chart: for i in 0..<n { layout.add([.bar(label: "Q\(i)", value: Double(i + 1) * 10)]) }
        }
        return layout
    }

    @Test("No text on a full board is smaller than 11 pt", arguments: Visual.Kind.allCases)
    func smallest(_ kind: Visual.Kind) {
        let layout = Self.fullest(kind)
        let scale = BoardPainter(layout: layout, starts: []).finalScale()
        // The smallest text each kind draws: arrow words and bar labels 13 pt, events, cells 15 pt.
        let smallest: CGFloat = kind == .flow || kind == .chart ? 13 : 15
        #expect(smallest * scale >= BoardStyle.morse.smallestText, "\(kind): scale \(scale)")
    }

    @Test("Boxes never overlap, and pieces never move once placed")
    func noOverlap() {
        var layout = BoardLayout(kind: .flow, title: "")
        layout.add([.node(id: "a", label: "Your words")])
        let first = layout.items
        layout.add([
            .node(id: "b", label: "Tokens"), .node(id: "c", label: "Numbers"), .edge(from: "a", to: "b", label: nil),
            .edge(from: "a", to: "c", label: nil),
        ])
        for i in 0..<5 { layout.add([.node(id: "x\(i)", label: "More")]) }
        #expect(Array(layout.items.prefix(first.count)) == first)
        let boxes = layout.items.compactMap { placed -> CGRect? in
            if case .box(_, let rect, _) = placed.item { rect } else { nil }
        }
        for (i, a) in boxes.enumerated() { for b in boxes[(i + 1)...] { #expect(!a.intersects(b)) } }
    }
}

/// A board stage that records what the turn told it, in order.
@MainActor
final class FakeBoard: Board {
    enum Call: Equatable {
        case show(Visual.Step)
        case finish, clear
    }
    var calls: [Call] = []
    func show(_ step: Visual.Step) { calls.append(.show(step)) }
    func finish() { calls.append(.finish) }
    func clear() { calls.append(.clear) }
}

/// The turn puts each sentence's pieces on the board as that sentence starts to play.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct BoardTurnTests {
    /// Runs a turn, ending each sentence as soon as it starts.
    private func playThrough(_ turn: AssistantTurn, _ question: Question) async -> AssistantTurn.Answer {
        let output = turn.output as! Queue
        let running = Task { await turn.run(question) }
        let player = Task {
            while !Task.isCancelled {
                output.next()
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        let answer = await running.value
        player.cancel()
        return answer
    }

    private func until(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test("Each sentence's pieces go up when it starts, never sooner; the voice hears no tags")
    func perSentence() async throws {
        let board = FakeBoard()
        let ears = Ears()
        let output = Queue()
        let turn = AssistantTurn(
            assistant: Writer(pieces: [
                #"[[board flow "Fridge"]] [[node c "Compressor"]] A pump squeezes "#,
                #"gas. [[node o "Coils"]] [[edge c o "hot"]] The heat escapes. [[edge c nowhere]]That's it."#,
            ]),
            voice: ears, output: output, provider: "Fake", board: board)
        let running = Task { await turn.run(Question(text: "How does a fridge work?")) }
        try await until { board.calls.count == 1 }
        try await Task.sleep(for: .milliseconds(50))
        #expect(
            board.calls == [
                .show(Visual.Step(kind: .flow, title: "Fridge", pieces: [.node(id: "c", label: "Compressor")]))
            ])
        output.next()
        try await until { board.calls.count == 2 }
        #expect(
            board.calls.last
                == .show(
                    Visual.Step(
                        kind: .flow, title: "Fridge",
                        pieces: [.node(id: "o", label: "Coils"), .edge(from: "c", to: "o", label: "hot")])))
        output.next()
        let answer = await running.value
        try await until { board.calls.last == .finish }
        #expect(ears.said.withLock { $0 } == ["A pump squeezes gas.", "The heat escapes.", "That's it."])
        #expect(answer.boardPieces == 3 && answer.droppedBoard == 1)
    }

    @Test("An answer draws a board or marks, whichever comes first, never both")
    func boardOrMarks() async throws {
        let board = FakeBoard()
        let drawing = FakeDrawing()
        let screen = DrawingTurnTests.screen
        let turn = AssistantTurn(
            assistant: Writer(pieces: [#"[[board flow "T"]] [[node a "A"]] First. [[circle 2]]Then the File menu."#]),
            voice: Ears(), output: Queue(), provider: "Fake", drawing: drawing, board: board)
        let answer = await playThrough(turn, Question(text: "q", screen: screen))
        try await until { board.calls.last == .finish }
        #expect(drawing.calls.allSatisfy { if case .show = $0 { false } else { true } })
        #expect(answer.boardPieces == 1 && answer.marks == 0 && answer.droppedMarks == 1)

        let board2 = FakeBoard()
        let drawing2 = FakeDrawing()
        let turn2 = AssistantTurn(
            assistant: Writer(pieces: [#"[[circle 2]]The File menu. [[board flow "T"]] [[node a "A"]] Then this."#]),
            voice: Ears(), output: Queue(), provider: "Fake", drawing: drawing2, board: board2)
        let answer2 = await playThrough(turn2, Question(text: "q", screen: screen))
        #expect(board2.calls.allSatisfy { if case .show = $0 { false } else { true } })
        // The mark itself may be drawn or miss its sentence here: this test plays sentences as fast as it can.
        #expect(answer2.boardPieces == 0 && answer2.droppedBoard == 1)
    }

    @Test("Stopping clears the board at once")
    func stop() async throws {
        let board = FakeBoard()
        let output = Queue(holds: true)
        let turn = AssistantTurn(
            assistant: Writer(
                pieces: [#"[[board flow "T"]] [[node a "A"]] First. "#, #"[[node b "B"]] Second."#],
                gap: .milliseconds(80)),
            voice: Ears(), output: output, provider: "Fake", board: board)
        let running = Task { await turn.run(Question(text: "q")) }
        try await until { !board.calls.isEmpty }
        running.cancel()
        _ = await running.value
        try await until { board.calls.last == .clear }
        try await Task.sleep(for: .milliseconds(200))
        #expect(board.calls.last == .clear)
        #expect(!board.calls.contains(.finish))
    }
}
