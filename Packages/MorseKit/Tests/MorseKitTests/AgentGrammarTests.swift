import Foundation
import Testing

@testable import MorseDo

@Suite struct AgentGrammarTests {
    private func parse(_ line: String) throws -> AgentCommand { try AgentCommand.parse(line) }

    private func reason(_ line: String) -> String? {
        do {
            _ = try AgentCommand.parse(line)
            return nil
        } catch {
            return error.reason
        }
    }

    @Test("Every command in the grammar reads to what it says")
    func commands() throws {
        #expect(try parse("move 10 20") == .move(PixelPoint(10, 20)))
        #expect(try parse("click 640 400") == .click(PixelPoint(640, 400), button: .left, count: 1))
        #expect(try parse("click 1.5 2 right x2") == .click(PixelPoint(1.5, 2), button: .right, count: 2))
        #expect(try parse("CLICK 3 4 x3 middle") == .click(PixelPoint(3, 4), button: .middle, count: 3))
        #expect(try parse("double 5 6") == .double(PixelPoint(5, 6)))
        #expect(try parse("drag 1 2 3 4") == .drag(from: PixelPoint(1, 2), to: PixelPoint(3, 4)))
        #expect(try parse("scroll 100 200 0 -5") == .scroll(at: PixelPoint(100, 200), dx: 0, dy: -5))
        #expect(try parse(#"type "hello, world""#) == .type("hello, world"))
        #expect(try parse(#"type #4 "sam@example.com""#) == .typeInto(4, "sam@example.com"))
        #expect(try parse("press return") == .press(KeyChord([], "return")))
        #expect(try parse("press cmd+shift+t") == .press(KeyChord([.shift, .command], "t")))
        #expect(try parse("key ctrl+tab") == .press(KeyChord([.control], "tab")))
        #expect(try parse("press cmd++") == .press(KeyChord([.command], "=")))
        #expect(try parse("press Enter") == .press(KeyChord([], "return")))
        // Windows' keys for the ends of a text do nothing on a Mac.
        #expect(try parse("press cmd+end") == .press(KeyChord([.command], "down")))
        #expect(try parse("press ctrl+shift+home") == .press(KeyChord([.shift, .command], "up")))
        #expect(try parse("press end") == .press(KeyChord([], "end")))
        #expect(try parse(#"choose #20 "Price: low to high""#) == .choose(20, "Price: low to high"))
        #expect(try parse("press #12") == .pressControl(12))
        #expect(try parse("focus #3") == .focus(3))
        #expect(try parse("wait 500") == .wait(500))
        #expect(try parse(#"say "Opening Gmail.""#) == .say("Opening Gmail."))
        #expect(try parse("done") == .done(nil))
        #expect(try parse(#"done "Opened Gmail""#) == .done("Opened Gmail"))
        // A model's stray token after done: still done, never a stuck run.
        #expect(try parse(#"done "Opened Gmail" кру"#) == .done("Opened Gmail"))
        #expect(try parse("done Opened") == .done(nil))
        #expect(try parse("  click   1 2  ") == .click(PixelPoint(1, 2), button: .left, count: 1))
    }

    @Test("Quoted text keeps its escapes: a quote, a backslash, a new line, a tab")
    func escapes() throws {
        #expect(try parse(#"type "say \"hi\"\n\tbye \\ \x""#) == .type("say \"hi\"\n\tbye \\ \\x"))
        #expect(try parse(#"type """#) == .type(""))
    }

    @Test("open takes an app, a web page, a bare domain or a mail draft, and nothing else")
    func open() throws {
        #expect(try parse(#"open "Safari""#) == .open(.app("Safari")))
        #expect(try parse(#"open "Google Chrome""#) == .open(.app("Google Chrome")))
        #expect(try parse(#"open "Mail.app""#) == .open(.app("Mail.app")))
        #expect(try parse(#"open "report.pdf""#) == .open(.app("report.pdf")))
        #expect(try parse(#"open "Package.swift""#) == .open(.app("Package.swift")))
        #expect(try parse(#"open "https://mail.google.com""#) == .open(.web(URL(string: "https://mail.google.com")!)))
        #expect(try parse("open gmail.com") == .open(.web(URL(string: "https://gmail.com")!)))
        #expect(try parse(#"open "github.com/trending""#) == .open(.web(URL(string: "https://github.com/trending")!)))
        let mail = "mailto:sam@example.com?subject=Hi&body=See%20you"
        #expect(try parse("open \"\(mail)\"") == .open(.mail(URL(string: mail)!)))
        #expect(reason(#"open "mailto:sam@example.com?cc=boss@example.com""#) != nil)
        #expect(reason(#"open "javascript:alert(1)""#) != nil)
        #expect(reason(#"open "file:///etc/passwd""#) != nil)
        #expect(reason(#"open "https://""#) != nil)
        #expect(reason("open") != nil)
    }

    @Test("A line it can't read exactly is refused with a reason, never guessed")
    func malformed() {
        let lines = [
            "", "   ", "hello there", "click", "click 10", "click ten 20", "click -1 5", "click 1 2 sideways",
            "click 1 2 x4", "drag 1 2 3", "scroll 1 2 0.5 1", "type hello", #"type "unclosed"#,
            #"type "a" "b""#, "press", "press cmd+nope", "press hyper+a", "press #0", "press #x", "focus 3",
            "wait", "wait 20000", "wait -1", "say hi", "hold shift", "click 1 2 left extra",
        ]
        for line in lines { #expect(reason(line) != nil, "\(line)") }
        #expect(reason(#"type "unclosed"#) == "unclosed quote")
        #expect(reason("hello there") == "unknown command")
        #expect(reason("wait 20000") == "wait is 0 to 10000 ms")
    }

    @Test("A chord is written back the way the planner writes it")
    func written() {
        #expect(KeyChord([.shift, .command], "t").written == "cmd+shift+t")
        #expect(KeyChord([], "f5").written == "f5")
    }

    @Test("Every command has a verb for timings, without its text or coordinates")
    func verbs() throws {
        #expect(try parse(#"type #2 "secret words""#).verb == "type")
        #expect(try parse("click 100 200").verb == "click")
        #expect(try parse(#"open "https://example.com/private""#).verb == "open")
    }

    @Test("A click takes one button and one count; counts and #N are plain digits")
    func strictNumbers() throws {
        let click = "click takes one button (left, right, middle) and one count (x1 to x3)"
        #expect(reason("click 1 1 left right") == click)
        #expect(reason("click 1 1 x2 x3") == click)
        #expect(reason("click 1 1 x+2") == click)
        #expect(reason("focus #+1") != nil)
        #expect(reason("type #１ \"a\"") != nil)
        #expect(try AgentCommand.parse("click 1 1 x2 right") == .click(PixelPoint(1, 1), button: .right, count: 2))
        // Models write `click #N` for a listed control: it presses it, and takes nothing more.
        #expect(try AgentCommand.parse("click #3") == .pressControl(3))
        #expect(reason("click #3 right") == "too many arguments")
    }

    @Test("+ is the = key, alone or held with modifiers")
    func plus() throws {
        #expect(try AgentCommand.parse("press +") == .press(KeyChord([], "=")))
        #expect(try AgentCommand.parse("press cmd++") == .press(KeyChord([.command], "=")))
    }

    @Test("An address or app name is one line")
    func oneLine() {
        #expect(reason("open \"https://mail.google.com\nrm -rf\"") == "open takes one line")
        #expect(reason("open \"Notes\u{7}\"") == "open takes one line")
        #expect(reason("open \"Notes\u{7F}\"") == "open takes one line")
        #expect(reason("open \"Notes\u{9B}\"") == "open takes one line")
        #expect(reason("open \"Notes\u{2028}file:///etc\"") == "open takes one line")
    }
}

@Suite struct CommandStreamTests {
    private func commands(_ lines: [PlannedLine]) -> [AgentCommand] {
        lines.compactMap { if case .command(let command, _) = $0 { command } else { nil } }
    }

    @Test("Each line is read the moment its newline arrives, however the text is split")
    func streams() {
        var stream = CommandStream()
        #expect(stream.feed("open gm").isEmpty)
        #expect(stream.feed("ail.com") == [])
        let first = stream.feed("\nclick 10 2")
        #expect(commands(first) == [.open(.web(URL(string: "https://gmail.com")!))])
        #expect(first.first == .command(.open(.web(URL(string: "https://gmail.com")!)), line: "open gmail.com"))
        #expect(
            commands(stream.feed("0\npress return\nwait 5")) == [
                .click(PixelPoint(10, 20), button: .left, count: 1), .press(KeyChord([], "return")),
            ])
        #expect(commands(stream.finish()) == [.wait(5)])
        #expect(stream.finish().isEmpty)
    }

    @Test("A partial last line waits: only finish() reads it, so a cut-off reply never runs it")
    func partial() {
        var stream = CommandStream()
        #expect(commands(stream.feed("press cmd+l\ntype \"flights to S")) == [.press(KeyChord([.command], "l"))])
        // The provider never said the reply ended: the caller drops the stream, nothing more runs.
        var whole = CommandStream()
        _ = whole.feed("press cmd+l\n")
        #expect(commands(whole.feed("type \"flights to SFO\"")).isEmpty)
        #expect(commands(whole.finish()) == [.type("flights to SFO")])
    }

    @Test("Malformed lines are reported in place and the stream goes on")
    func malformed() {
        var stream = CommandStream()
        let lines = stream.feed("Sure! Here's the plan:\nclick 1 2\ntype unquoted\npress return\n")
        #expect(lines.count == 4)
        guard case .unreadable(let line, let error) = lines[0] else {
            Issue.record("expected an unreadable line")
            return
        }
        #expect(line == "Sure! Here's the plan:" && error.reason == "unknown command")
        guard case .unreadable(_, let typed) = lines[2] else {
            Issue.record("expected an unreadable line")
            return
        }
        #expect(typed.reason == "type takes text in double quotes")
        #expect(commands(lines) == [.click(PixelPoint(1, 2), button: .left, count: 1), .press(KeyChord([], "return"))])
    }

    @Test("Blank lines, code fences and Windows line ends are skipped")
    func fences() {
        var stream = CommandStream()
        let lines = stream.feed("```\r\n\r\n  \nopen \"Safari\"\r\n```text\n")
        #expect(lines == [.command(.open(.app("Safari")), line: "open \"Safari\"")])
    }

    @Test("done ends the reply: nothing after it is read")
    func done() {
        var stream = CommandStream()
        let lines = stream.feed("open gmail.com\ndone \"Opened\"\nclick 1 2\n")
        #expect(commands(lines) == [.open(.web(URL(string: "https://gmail.com")!)), .done("Opened")])
        #expect(stream.isDone)
        #expect(stream.feed("press return\n").isEmpty)
        #expect(stream.finish().isEmpty)
    }
}

@Suite struct FrameGeometryTests {
    /// A 1728×1117-point display beside the main one, captured at 1280×827 pixels.
    let geometry = FrameGeometry(
        pixels: CGSize(width: 1280, height: 827), display: CGRect(x: 1512, y: 0, width: 1728, height: 1117))

    @Test("Picture pixels map to the display's global points")
    func points() throws {
        #expect(geometry.point(PixelPoint(0, 0)) == CGPoint(x: 1512, y: 0))
        let middle = try #require(geometry.point(PixelPoint(640, 413.5)))
        #expect(abs(middle.x - (1512 + 864)) < 0.001 && abs(middle.y - 558.5) < 0.001)
        let corner = try #require(geometry.point(PixelPoint(1279, 826)))
        #expect(corner.x < 1512 + 1728 && corner.y < 1117)
    }

    @Test("A point outside the picture maps to nothing")
    func outside() {
        #expect(geometry.point(PixelPoint(1280, 10)) == nil)
        #expect(geometry.point(PixelPoint(10, 827)) == nil)
        #expect(geometry.point(PixelPoint(10, 900)) == nil)
        #expect(FrameGeometry(pixels: .zero, display: .zero).point(PixelPoint(0, 0)) == nil)
    }

    @Test("An edge-aligned crop stays inside the picture when two half-pixels round up")
    func alignedCrop() {
        let display = CGRect(x: -2560, y: 0, width: 2560, height: 1440)
        let frame = FrameGeometry(pixels: CGSize(width: 1280, height: 720), display: display)
        #expect(
            frame.pixelRect(of: CGRect(x: -2535, y: 25, width: 2535, height: 1415))
                == CGRect(x: 13, y: 13, width: 1267, height: 707))
        #expect(
            frame.pixelRect(of: CGRect(x: -1, y: 1439, width: 1, height: 1))
                == CGRect(x: 1279, y: 719, width: 1, height: 1))
    }

    @Test("A control's frame becomes picture pixels, clipped to the display")
    func rects() {
        #expect(
            geometry.pixelRect(of: CGRect(x: 1512 + 864, y: 216, width: 108, height: 27))
                == CGRect(x: 640, y: 160, width: 80, height: 20))
        #expect(geometry.pixelRect(of: CGRect(x: 0, y: 0, width: 100, height: 100)) == nil)
        #expect(
            geometry.pixelRect(of: CGRect(x: 1500, y: 0, width: 24, height: 27))
                == CGRect(x: 0, y: 0, width: 9, height: 20))
    }
}
