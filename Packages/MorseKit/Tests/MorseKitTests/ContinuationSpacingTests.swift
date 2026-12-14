import MorseCore
import Testing

// Test target only. A process ID doesn't identify a field or a caret. KeyMonitor
// doesn't watch edits or clicks with combination shortcuts, and a posted ⌘V
// doesn't confirm insertion. Never infer continuity from two matching apps.
private enum Continuity {
    case verified, unknown, edit, selection, click, focusChange

    func insertion(_ text: String, after last: Character?, in place: Place) -> String {
        guard self == .verified, place == .aiChat, let last, ".!?".contains(last),
            text.first?.isLetter == true
        else { return text }
        return " " + text
    }
}

@Suite("Continuation spacing prototype (disabled in the app)")
struct ContinuationSpacingTests {
    @Test("Two uninterrupted sentences in the same chat field have one space")
    func join() {
        let first = "Fix the tests."
        let next = Continuity.verified.insertion("Keep the API stable.", after: first.last, in: .aiChat)
        #expect(first + next == "Fix the tests. Keep the API stable.")
        #expect(Continuity.verified.insertion("useState", after: "?", in: .aiChat) == " useState")
    }

    @Test(
        "Any interruption or doubt keeps the new take literal",
        arguments: [Continuity.unknown, .edit, .selection, .click, .focusChange])
    fileprivate func reset(_ continuity: Continuity) {
        #expect(continuity.insertion("API_KEY", after: ".", in: .aiChat) == "API_KEY")
    }

    @Test("Leave code, non-chat fields, whitespace and punctuation alone")
    func literal() {
        for place in [Place.terminal, .codeEditor, .prose] {
            #expect(Continuity.verified.insertion("AppModel", after: ".", in: place) == "AppModel")
        }
        for last: Character? in [nil, " ", "\n", "x", "/"] {
            #expect(Continuity.verified.insertion("Keep", after: last, in: .aiChat) == "Keep")
        }
        for next in ["", " Keep", "\nKeep", ".swift", ",", "--dry-run"] {
            #expect(Continuity.verified.insertion(next, after: ".", in: .aiChat) == next)
        }
    }
}
