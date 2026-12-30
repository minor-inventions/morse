import MorseDictation
import Testing

@Suite struct CursorJoinTests {
    @Test(
        "A dictation takes the space and the case its place in the text needs",
        arguments: [
            ("I went to", "The store.", " the store."),
            ("I went to ", "The store.", "the store."),
            ("Thanks,", "And see you.", " and see you."),
            ("It works (mostly)", "But slowly", " but slowly"),
            ("Wait,", "Don’t go", " don’t go"),
            ("Wait,", "It's fine", " it's fine"),
            // A new sentence, line or field.
            ("Done.", "The next one", " The next one"),
            ("Really? ", "The next one", "The next one"),
            ("The meeting is over.", "the next one starts at noon", " the next one starts at noon"),
            ("Really?", "that was quick", " that was quick"),
            ("Note:", "The next one", " The next one"),
            ("Hi Priya,\n", "The plan", "The plan"),
            ("Hi Priya,\n  ", "The plan", "The plan"),
            ("- ", "The plan", "The plan"),
            ("", "The plan", "The plan"),
            ("   ", "The plan", "The plan"),
            // Names, acronyms and code keep theirs.
            ("I met", "Sarah", " Sarah"),
            ("I met", "Will", " Will"),
            ("Then", "I left", " I left"),
            ("Then", "I'm off", " I'm off"),
            ("Ask", "IT about it", " IT about it"),
            ("Call", "AppModel.swift", " AppModel.swift"),
            ("see you in", "May", " May"),
            ("We write", "Go code", " Go code"),
            ("built with", "Next.js", " Next.js"),
            ("We ran an", "A/B test", " A/B test"),
            ("Plan", "A", " A"),
            ("I read", "The Great Gatsby", " The Great Gatsby"),
            ("this is", "A plan", " a plan"),
            ("I went to", "Best Buy today", " Best Buy today"),
            ("I asked", "Open AI", " Open AI"),
            ("on", "First Avenue", " First Avenue"),
            ("I saw", "Get Out", " Get Out"),
            ("It's in", "Keep", " Keep"),
            ("Thanks,", "And Sarah agrees", " and Sarah agrees"),
            ("Thanks,", "When I’m back", " when I’m back"),
            // A sentence that ended inside its quotes or brackets, and a list's own mark.
            ("He said \"Stop.\" ", "Then he left", "Then he left"),
            ("He said “Stop.” ", "Then he left", "Then he left"),
            ("(It worked.) ", "The next one", "The next one"),
            ("1) ", "The plan", "The plan"),
            ("b) ", "The plan", "The plan"),
            ("- [ ] ", "The plan", "The plan"),
            ("- [x] ", "The plan", "The plan"),
            // Code, Markdown and addresses.
            ("self.", "title", "title"),
            ("key=", "The value", "The value"),
            ("$", "price", "price"),
            ("<", "div", "div"),
            ("~", "home", "home"),
            ("\\", "Now", "Now"),
            ("**", "The end", "The end"),
            ("`", "The end", "The end"),
            ("https://example.", "Com", "Com"),
            ("—", "And so", "And so"),
            ("«", "The end", "The end"),
            ("¿", "Why", "Why"),
            ("\u{FEFF}", "The plan", "The plan"),
            ("Hi,\n\u{200B}", "The plan", "The plan"),
            // Brackets, quotes and marks.
            ("He said \"", "The end", "The end"),
            ("He said \"no\"", "And left", " and left"),
            ("(", "The end", "The end"),
            ("/", "The end", "The end"),
            ("Hello", ", world", ", world"),
            ("今日は", "東京", "東京"),
            ("50%", "The end", " The end"),
            ("Great 🎉", "The end", " The end"),
        ])
    func joins(before: String, spoken: String, expected: String) {
        let join = CursorJoin(after: before, spoken)
        #expect(join.prefix + join.body == expected)
    }

    @Test(
        "After the user's own last dictation the space it needs stays",
        arguments: [
            ("Done.", "npm install fails", " npm install fails"),
            ("Here's the plan:", "iPhone first", " iPhone first"),
            ("Write to sam@example.com.", "The next one", " The next one"),
            ("I waited —", "And then left", " And then left"),
            ("I went to", "The store", " the store"),
        ])
    func continues(before: String, spoken: String, expected: String) {
        let join = CursorJoin(after: before, spoken, space: " ")
        #expect(join.prefix + join.body == expected)
    }
}
