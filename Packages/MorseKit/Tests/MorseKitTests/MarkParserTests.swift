import Testing

@testable import MorseOverlay

/// The drawing protocol as the model writes it.
@Suite struct MarkParserTests {
    /// Runs `chunks` through a parser: the text it lets through, and the marks.
    private func parse(_ chunks: [String]) -> (text: String, marks: [Mark], dropped: Int) {
        var parser = MarkParser()
        var text = ""
        var marks: [Mark] = []
        for piece in chunks.flatMap({ parser.add($0) }) + parser.finish() {
            switch piece {
            case .text(let words): text += words
            case .mark(let mark): marks.append(mark)
            }
        }
        return (text, marks, parser.dropped)
    }

    @Test("Every kind of mark is read, and none of it is left in the text")
    func kinds() {
        let answer = """
            A [[point 3]]b [[circle 21]]c [[highlight #4]]d [[underline 5]]e \
            [[arrow 12 "then Export"]]f [[label 7 “PDF or Word”]]g [[clear]]h [[circle: 9]]i [[point @640,212]]j
            """
        let (text, marks, dropped) = parse([answer])
        #expect(text == "A b c d e f g h i j")
        #expect(
            marks == [
                Mark(.point, .element(3)), Mark(.circle, .element(21)), Mark(.highlight, .element(4)),
                Mark(.underline, .element(5)), Mark(.arrow, .element(12), text: "then Export"),
                Mark(.label, .element(7), text: "PDF or Word"), Mark(.clear), Mark(.circle, .element(9)),
                Mark(.point, .pixel(x: 640, y: 212)),
            ])
        #expect(dropped == 0)
    }

    @Test("A mark cut anywhere across the stream comes out whole, and never as text")
    func streamedAtEveryCut() {
        let answer = #"Open the menu [[arrow 12 "then Export"]] and pick PDF. It's [[circle 3]]here."#
        let whole = parse([answer])
        for cut in 1..<answer.count {
            let index = answer.index(answer.startIndex, offsetBy: cut)
            let split = parse([String(answer[..<index]), String(answer[index...])])
            #expect(split.text == whole.text, "cut at \(cut)")
            #expect(split.marks == whole.marks, "cut at \(cut)")
        }
        // One character at a time, as a slow stream might.
        let trickle = parse(answer.map { String($0) })
        #expect(trickle.text == whole.text && trickle.marks == whole.marks)
        #expect(!whole.text.contains("[") && !whole.text.contains("]"))
    }

    @Test(
        "Malformed marks are dropped, not spoken and not drawn",
        arguments: [
            "[[circle]]", "[[circle 0]]", "[[circle -3]]", "[[circle twelve]]", "[[circle 1.5]]", "[[wiggle 3]]",
            "[[node t]]", "[[edge a]]", "[[board pie \"x\"]]", "[[label 4]]", "[[circle 3 \"a\" \"b\"]]",
            "[[arrow 3 \"unclosed]]",
            "[[point @12]]", "[[point @-4,9]]", "[[point @x,y]]", "[[clear 3]]", "[[]]", "[[ ]]",
            "[[circle 3 4 5 6]]", "[[circle ３]]",
        ])
    func malformed(_ mark: String) {
        let (text, marks, dropped) = parse(["Look ", mark, " there."])
        #expect(marks.isEmpty)
        #expect(text == "Look  there.")
        #expect(dropped == 1)
    }

    @Test("A mark unclosed at the end, broken across lines, or running on too long is dropped whole")
    func unclosed() {
        #expect(parse(["It's here [[circle 3"]).text == "It's here ")
        let broken = parse(["Here [[circle\n21]] next."])
        #expect(broken.text == "Here  next." && broken.marks.isEmpty && broken.dropped == 1)
        let words = String(repeating: "x", count: 170)
        let long = parse(["A [[label 12 \"", words, "\"]] b"])
        #expect(long.text == "A  b" && long.marks.isEmpty)
        // A stray "[[" never closed only swallows so much; the rest is spoken.
        let stray = parse(["Odd [[ " + String(repeating: "y", count: 600) + " end."])
        #expect(stray.text.hasSuffix(" end.") && stray.text.count < 300)
    }

    @Test("Single brackets are ordinary text")
    func singleBrackets() {
        let (text, marks, _) = parse(["Arrays [like this] and a [", "b] and x[0] stay."])
        #expect(text == "Arrays [like this] and a [b] and x[0] stay.")
        #expect(marks.isEmpty)
        #expect(parse(["Ends with ["]).text == "Ends with [")
    }

    @Test("A label's words are kept short")
    func longLabel() {
        let words = String(repeating: "word ", count: 20)
        let mark = Mark(parsing: "label 3 \"\(words)\"")
        #expect(mark?.text?.count == Mark.longestText)
        #expect(mark?.text?.hasSuffix("…") == true)
    }
}

/// Marks name things the way they show on screen.
@Suite struct DescribedMarkTests {
    @Test(
        "Descriptions, with or without a number, and arrows and labels with words",
        arguments: [
            (#"circle "Export button""#, Mark(.circle, .described("Export button", element: nil))),
            (#"circle 12 "Export button""#, Mark(.circle, .described("Export button", element: 12))),
            (#"point #12 “Export”"#, Mark(.point, .described("Export", element: 12))),
            (#"highlight "Permission denied""#, Mark(.highlight, .described("Permission denied", element: nil))),
            (
                #"arrow "Export button" "then Export""#,
                Mark(.arrow, .described("Export button", element: nil), text: "then Export")
            ),
            (
                #"arrow 4 "Export button" "then Export""#,
                Mark(.arrow, .described("Export button", element: 4), text: "then Export")
            ),
            (#"arrow "Share button""#, Mark(.arrow, .described("Share button", element: nil))),
            (#"label "Format" "PDF or Word""#, Mark(.label, .described("Format", element: nil), text: "PDF or Word")),
            // v2's forms still read the same.
            (#"arrow 12 "then Export""#, Mark(.arrow, .element(12), text: "then Export")),
            (#"label 7 "PDF or Word""#, Mark(.label, .element(7), text: "PDF or Word")),
            ("circle 21", Mark(.circle, .element(21))),
            ("point @640,212", Mark(.point, .pixel(x: 640, y: 212))),
        ])
    func parses(_ body: String, _ mark: Mark) {
        #expect(Mark(parsing: body) == mark)
    }

    @Test(
        "Malformed descriptions are dropped",
        arguments: [
            #"label "Format""#, #"circle "a" "b""#, #"circle """#, #"circle "Export" junk"#, "circle Export button",
            #"arrow "a" "b" "c""#,
        ])
    func malformed(_ body: String) {
        #expect(Mark(parsing: body) == nil)
    }

    @Test("A description is cut to a sane length")
    func reference() {
        let long = String(repeating: "word ", count: 60)
        let mark = Mark(parsing: "circle \"\(long)\"")
        guard case .described(let text, _) = mark?.target else {
            Issue.record("not described")
            return
        }
        #expect(text.count == Mark.longestDescription)
    }
}
