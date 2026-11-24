import Foundation
import Testing

@testable import MorseCore

/// What the rules make of `text` in a terminal.
private func ruled(_ text: String) -> String {
    TextRules.standard.apply(text, in: .terminal).text
}

@Suite struct CodeRulesTests {
    @Test(
        "A port after localhost gets its colon",
        arguments: [
            ("kill the dev server on local host3000", "kill the dev server on localhost:3000"),
            ("open localhost 8080 in the browser", "open localhost:8080 in the browser"),
            ("it's on localhost colon 5173.", "it's on localhost:5173."),
            ("it's on localhost:3000 already", "it's on localhost:3000 already"),
            ("the localhost page", "the localhost page"),
        ])
    func ports(heard: String, expected: String) {
        #expect(ruled(heard) == expected)
    }

    @Test(
        "Said underscores join the words either side, in capitals when an acronym starts it",
        arguments: [
            ("Run pytest on test underscore pipeline.py.", "Run pytest on test_pipeline.py."),
            ("Put a p. i. underscore key in the file.", "Put API_KEY in the file."),
            ("Set API underscore key first.", "Set API_KEY first."),
            ("read max underscore retry underscore count", "read max_retry_count"),
            ("rename User underscore id", "rename user_id"),
        ])
    func underscores(heard: String, expected: String) {
        #expect(ruled(heard) == expected)
    }

    @Test(
        "A dot file isn't glued to the word before it",
        arguments: [
            ("Put it in the.env file.", "Put it in the .env file."),
            ("add it to.gitignore", "add it to .gitignore"),
            ("open AppModel.swift", "open AppModel.swift"),
        ])
    func dotFiles(heard: String, expected: String) {
        #expect(ruled(heard) == expected)
    }

    @Test(
        "\"The at\" is never English, so it's an attribute",
        arguments: [
            ("Add the at state wrapper.", "Add the @State wrapper."),
            ("Use the at property decorator.", "Use the @property decorator."),
            ("Mark it with an at objc attribute.", "Mark it with an @objc attribute."),
        ])
    func attributes(heard: String, expected: String) {
        #expect(ruled(heard) == expected)
    }

    @Test(
        "Everyday sentences are left alone",
        arguments: [
            "I want to underscore the point.",
            "This will underscore how slow it is.",
            "Type the at sign.",
            "Look at test results at the end.",
            "We met at state level.",
            "The host is local. Port 80 is open.",
            "We're done. Go home.",
            "Please underscore every heading, then underscore each title.",
            "Ask the local host, 25 guests are coming.",
            "Add a dash of salt.",
            "I'll be there in five minutes.",
            "It's minus two degrees outside.",
            "Meet me at the hotel at 8.",
            "Wait in line, two at a time.",
        ])
    func everydayEnglish(text: String) {
        #expect(ruled(text) == text)
    }

    @Test(
        "Every rule is off in prose, and applies in every code place",
        arguments: [
            "kill the dev server on local host3000", "Set API underscore key first.", "Put it in the.env file.",
            "Add the at state wrapper.", "cargo build dash dash release", "git commit dash m", "port eighty eighty",
            "Return a four oh four.",
        ])
    func places(text: String) {
        #expect(TextRules.standard.apply(text, in: .prose).text == text)
        for place in Place.code { #expect(TextRules.standard.apply(text, in: place).text != text) }
    }

    @Test("Rule ids are unique, so eval counts and click-to-fix can name them")
    func uniqueIDs() {
        let ids = TextRules.standard.rules.map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}
