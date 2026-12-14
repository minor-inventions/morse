import Foundation
import Testing

@testable import MorseAgent
@testable import MorseModels
@testable import MorseOverlay

/// Code blocks come out of the stream as the canvas's page, however they're cut.
@Suite struct PageSplitterTests {
    private func run(_ chunks: [String]) -> (text: String, page: String) {
        var splitter = PageSplitter()
        var text = ""
        var page = ""
        for piece in chunks.flatMap({ splitter.add($0) }) + splitter.finish() {
            switch piece {
            case .text(let t): text += t
            case .page(let p): page += p
            }
        }
        return (text, page)
    }

    @Test("A code block is the page, its language word dropped, and it ends the sentence before it")
    func block() {
        let out = run(["Here it is. ```html\n<p>Hi</p>\n``` Then more."])
        #expect(out.page == "<p>Hi</p>\n")
        #expect(out.text == "Here it is. \n Then more.")
    }

    @Test("A fence cut across chunks, a character at a time, gives the same")
    func cut() {
        let whole = "Intro.\n```html\n<b>x</b>```Done."
        #expect(run(whole.map(String.init)) == run([whole]))
        #expect(run(whole.map(String.init)).page == "<b>x</b>")
    }

    @Test("One or two backticks are text; a block left open ends with the answer")
    func ticks() {
        #expect(run(["Use `ls` or ``x``."]).text == "Use `ls` or ``x``.")
        #expect(run(["A.```\n<p>never closed"]).page == "<p>never closed")
    }
}

/// The canvas tags and the page ride the sentence cutter.
@Suite struct PageSentencesTests {
    @Test("The canvas's title is handed over once, as soon as its tag is read; the page as written")
    func handOver() {
        var cutter = MarkedSentences()
        _ = cutter.add(#"[[canvas "Rates"]] Short answer first. "#)
        #expect(cutter.takeCanvas() == "Rates")
        #expect(cutter.takeCanvas() == nil)
        _ = cutter.add("```html\n<p data-step=\"1\">A</p>")
        #expect(cutter.takePage() == "<p data-step=\"1\">A</p>")
        let rest = cutter.add("<p>B</p>```\n[[step 1]] First part. ") + cutter.finish()
        #expect(cutter.takePage() == "<p>B</p>")
        #expect(rest.contains { $0.text == "First part." && $0.visuals == [.step(1)] })
        #expect(!rest.contains { $0.text.contains("<p>") })
    }

    @Test("Bad canvas tags are dropped, not spoken")
    func bad() {
        for tag in ["[[canvas]]", "[[step x]]", "[[step 0]]", "[[canvas a b]]"] {
            var cutter = MarkedSentences()
            let out = cutter.add("\(tag) Fine. ") + cutter.finish()
            #expect(out.map(\.text).joined() == "Fine.")
            #expect(out.allSatisfy { $0.visuals.isEmpty })
        }
    }
}

@MainActor
final class FakePageCanvas: PageCanvas {
    enum Call: Equatable {
        case open(String), show(String), light(Int), fade, clear
    }
    var calls: [Call] = []
    func open(_ title: String) { calls.append(.open(title)) }
    func show(_ html: String) { calls.append(.show(html)) }
    func light(_ step: Int) { calls.append(.light(step)) }
    func fade() { calls.append(.fade) }
    func clear() { calls.append(.clear) }
}

/// When the canvas opens, fills, lights and goes.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct PageStageTests {
    @Test("Writes before it opens are ignored; writes are batched; a light shows what's written first")
    func batches() async throws {
        let canvas = FakePageCanvas()
        let stage = PageStage(canvas: canvas, linger: .milliseconds(20), every: .milliseconds(30))
        stage.write("<p>lost</p>")
        stage.open("T")
        stage.write("<p>a</p>")
        stage.write("<p>b</p>")
        #expect(canvas.calls == [.open("T")])
        // Two writes, one show, whenever the batch comes due (a busy machine may be late).
        for _ in 0..<400 where canvas.calls.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(canvas.calls == [.open("T"), .show("<p>a</p><p>b</p>")])
        stage.write("<p>c</p>")
        stage.light(1)
        #expect(canvas.calls.suffix(2) == [.show("<p>a</p><p>b</p><p>c</p>"), .light(1)])
        stage.finish()
        for _ in 0..<400 where canvas.calls.last != .fade { try await Task.sleep(for: .milliseconds(5)) }
        #expect(canvas.calls.last == .fade)
    }

    @Test("A stop clears it at once and a late leave never fires")
    func stop() async throws {
        let canvas = FakePageCanvas()
        let stage = PageStage(canvas: canvas, linger: .milliseconds(20))
        stage.open("T")
        stage.finish()
        stage.clear()
        try await Task.sleep(for: .milliseconds(60))
        #expect(canvas.calls == [.open("T"), .clear])
        #expect(stage.html.isEmpty)
    }

    @Test("A page past the longest is cut")
    func longest() {
        let stage = PageStage(canvas: FakePageCanvas())
        stage.open("T")
        stage.write(String(repeating: "x", count: PageStage.longest + 50))
        #expect(stage.html.count == PageStage.longest)
        stage.clear()
    }
}

@MainActor
final class FakePage: Page {
    enum Call: Equatable {
        case open(String), write(String), light(Int), finish, clear
    }
    var calls: [Call] = []
    func open(_ title: String) { calls.append(.open(title)) }
    func write(_ html: String) { calls.append(.write(html)) }
    func light(_ step: Int) { calls.append(.light(step)) }
    func finish() { calls.append(.finish) }
    func clear() { calls.append(.clear) }
}

/// The turn opens the canvas on its tag, writes the page while the intro is spoken, and
/// lights each step as its sentence starts.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct PageTurnTests {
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

    static let answer = [
        #"[[canvas "Three databases"]] Here's how they differ. "#,
        "```html\n<table><tr data-step=\"1\"><td>Postgres</td></tr>",
        "<tr data-step=\"2\"><td>SQLite</td></tr></table>\n```\n",
        "[[step 1]] Postgres is a server. [[node a \"A\"]] [[step 2]] SQLite is a file. ",
        #"[[circle "File menu"]]That's all."#,
    ]

    @Test("A canvas can point at its source and still refuses a second diagram")
    func flow() async throws {
        let page = FakePage()
        let ears = Ears()
        let turn = AssistantTurn(
            assistant: Writer(pieces: Self.answer), voice: ears, output: Queue(), provider: "Fake",
            drawing: FakeDrawing(), board: FakeBoard(), page: page)
        let answer = await playThrough(
            turn, Question(text: "q", screen: DrawingTurnTests.screen, capabilities: .standard(cloud: true)))
        try await until { page.calls.last == .finish }
        #expect(page.calls.first == .open("Three databases"))
        let written = page.calls.compactMap { if case .write(let html) = $0 { html } else { nil } }.joined()
        #expect(written.contains("<td>Postgres</td>") && written.contains("<td>SQLite</td>"))
        let firstLight = page.calls.firstIndex(of: .light(1))
        let lastWrite = page.calls.lastIndex { if case .write = $0 { true } else { false } }
        #expect(firstLight != nil && lastWrite != nil && lastWrite! < firstLight!)
        #expect(page.calls.contains(.light(2)))
        let said = ears.said.withLock { $0 }
        #expect(said.first == "Here's how they differ.")
        #expect(!said.joined().contains("<"))
        #expect(answer.canvas && answer.pageCharacters > 0)
        #expect(answer.boardPieces == 0 && answer.droppedBoard == 1 && answer.marks == 1)
    }

    @Test("The same sentence lights a page step and points at the matching source")
    func stepAndSource() async throws {
        let page = FakePage()
        let drawing = FakeDrawing()
        let turn = AssistantTurn(
            assistant: Writer(pieces: [
                #"[[canvas "Menu"]] Look here. "#, "```html\n<b data-step=\"1\">File</b>\n```\n",
                "[[step 1]][[circle 2]] Open File.",
            ]),
            voice: Ears(), output: Queue(), provider: "Fake", drawing: drawing, page: page)
        let answer = await playThrough(
            turn, Question(text: "q", screen: DrawingTurnTests.screen, capabilities: .standard(cloud: true)))
        try await until { page.calls.last == .finish }
        #expect(page.calls.contains(.light(1)))
        #expect(answer.marks == 1 && answer.droppedMarks == 0)
        #expect(answer.text == "Look here. Open File.")
        #expect(drawing.calls.first == .show([.draw(Placed(.circle, CGRect(x: 10, y: 10, width: 40, height: 20)))]))
    }

    @Test("With no page given (a local brain), the canvas tags and page are dropped and nothing is spoken of them")
    func noPage() async throws {
        let ears = Ears()
        let turn = AssistantTurn(
            assistant: Writer(pieces: Self.answer), voice: ears, output: Queue(), provider: "Fake")
        let answer = await playThrough(turn, Question(text: "q"))
        #expect(!answer.canvas)
        #expect(!ears.said.withLock { $0 }.joined().contains("<"))
    }

    @Test("A stop clears the canvas, and nothing queued shows after")
    func stop() async throws {
        let page = FakePage()
        let turn = AssistantTurn(
            assistant: Writer(pieces: Self.answer), voice: Ears(), output: Queue(), provider: "Fake", page: page)
        let running = Task { await turn.run(Question(text: "q", capabilities: .standard(cloud: true))) }
        try await until { page.calls.contains(.open("Three databases")) }
        running.cancel()
        _ = await running.value
        try await until { page.calls.last == .clear }
        try await Task.sleep(for: .milliseconds(50))
        #expect(page.calls.last == .clear)
    }

    @Test("The prompt tells only canvas questions about the canvas")
    func prompt() {
        let local = AssistantPrompt.instructions(Question(text: "q", capabilities: .standard(cloud: false)))
        let cloud = AssistantPrompt.instructions(Question(text: "q", capabilities: .standard(cloud: true)))
        #expect(!local.contains(CanvasCapability.brief(page: AssistantPrompt.page)))
        #expect(cloud.hasSuffix(CanvasCapability.brief(page: AssistantPrompt.page)))
    }

    @Test("A cloud brain gets the canvas in place of the board; a local one the board (ADR 0039)")
    func cloudOrLocal() {
        let cloud = AssistantPrompt.instructions(Question(text: "q", capabilities: .standard(cloud: true)))
        let local = AssistantPrompt.instructions(Question(text: "q", capabilities: .standard(cloud: false)))
        #expect(cloud.hasPrefix(AssistantPrompt.core) && local.hasPrefix(AssistantPrompt.core))
        #expect(!cloud.contains("[[board"))
        #expect(!local.contains("[[canvas"))
    }

    @Test("The canvas brief states the panel's real size and everything the sanitizer takes out")
    func brief() {
        let page = BoardStyle.canvasPage
        let brief = CanvasCapability.brief(page: page)
        #expect(brief.contains("\(Int(page.width)) points wide and at most \(Int(page.height)) tall"))
        #expect(!brief.contains("{width}") && !brief.contains("{height}"))
        // The size comes with the question, from the panel, not from the prompt.
        let asked = AssistantPrompt.instructions(
            Question(text: "q", capabilities: .standard(cloud: true), page: CGSize(width: 500, height: 300)))
        #expect(asked.contains("500 points wide and at most 300 tall"))
        // Every worked example's drawing, scaled to the page's width (width="100%"), fits its height.
        let boxes = brief.matches(of: /viewBox="0 0 (\d+) (\d+)" width="100%"/)
        #expect(boxes.count == 4)
        for box in boxes {
            let (w, h) = (Double(box.1)!, Double(box.2)!)
            #expect(h / w * page.width <= page.height, "a \(Int(w))×\(Int(h)) example is too tall for the page")
        }
        #expect(
            brief.contains("Anything past \(PageStage.longest.formatted(.number.locale(Locale(identifier: "en_US"))))"))
        for stated in [
            "no JavaScript", "javascript:", "feImage", "data:image", "url() to anything", "@import", "@font-face",
            "image-set()", "backslash escapes", "panel, title, loading or page", "reduced motion", "13 points",
            "data-step", "transparent",
        ] {
            #expect(brief.contains(stated), "the brief doesn't say \(stated)")
        }
        // Colors come only from the theme the shell defines, so a page reads in light and dark.
        let hues = CanvasTheme.hueNames.map { "--\($0)" }
        for name in ["--fg", "--muted", "--accent", "--line", "--surface", "--bg"] + hues {
            #expect(brief.contains("var(\(name))"), "the brief doesn't name \(name)")
            #expect(PageShell.html().contains("\(name):"), "the shell doesn't set \(name)")
        }
        #expect(brief.range(of: #"rgb\(|#[0-9a-fA-F]{3,6}\b"#, options: .regularExpression) == nil)
        // The how-to and five worked examples, each written the way the brief asks.
        #expect(brief.components(separatedBy: "[[canvas \"").count == 7)
        #expect(brief.components(separatedBy: "```html").count == 7)
        // Physical things are drawn as themselves, and at least three examples show how (ADR 0042).
        #expect(brief.contains("Draw the thing itself"))
        let physical = [
            "How does a car run?", "How does a four-stroke engine work?", "How does a fridge keep food cold?",
        ]
        for asked in physical {
            #expect(brief.contains("Asked \"\(asked)\""), "no worked example for \(asked)")
        }
        // Every color variable the brief uses is one the shell sets.
        for used in brief.matches(of: /var\(--([a-z]+)\)/) {
            #expect(PageShell.html().contains("--\(used.1):"), "the shell doesn't set --\(used.1)")
        }
    }
}

/// The web panel's shell: what's allowed to load and run.
@Suite struct PageShellTests {
    @Test("The CSP loads nothing but inline styles and data images, and the page runs no script")
    func csp() {
        let csp = PageShell.csp
        #expect(csp.hasPrefix("default-src 'none'"))
        #expect(csp.contains("script-src 'none'") && csp.contains("connect-src 'none'"))
        #expect(!csp.contains("http") && !csp.contains("*"))
        #expect(PageShell.html().contains(csp))
        #expect(OverlayPage.blockAll.contains(#""url-filter":".*""#) && OverlayPage.blockAll.contains("block"))
    }

    @Test("Strings go to the shell's functions as safe literals")
    func json() {
        #expect(OverlayPage.json("a\"b</script>\n") == #""a\"b<\/script>\n""#)
    }
}
