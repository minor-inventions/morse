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
            // Brackets, quotes and marks.
            ("He said \"", "The end", "The end"),
            ("He said \"no\"", "And left", " and left"),
            ("(", "The end", "The end"),
            ("/", "The end", "The end"),
            ("Hello", ", world", ", world"),
            ("今日は", "東京", "東京"),
            ("Great 🎉", "The end", " The end"),
        ])
    func joins(before: String, spoken: String, expected: String) {
        let join = CursorJoin(after: before, spoken)
        #expect(join.prefix + join.body == expected)
    }
}
