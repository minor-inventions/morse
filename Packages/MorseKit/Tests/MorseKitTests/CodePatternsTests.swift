import Foundation
import Testing

@testable import MorseCore

@Suite struct CodePatternsTests {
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
        #expect(CodePatterns.apply(heard) == expected)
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
        #expect(CodePatterns.apply(heard) == expected)
    }

    @Test(
        "A dot file isn't glued to the word before it",
        arguments: [
            ("Put it in the.env file.", "Put it in the .env file."),
            ("add it to.gitignore", "add it to .gitignore"),
            ("open AppModel.swift", "open AppModel.swift"),
        ])
    func dotFiles(heard: String, expected: String) {
        #expect(CodePatterns.apply(heard) == expected)
    }

    @Test(
        "\"The at\" is never English, so it's an attribute",
        arguments: [
            ("Add the at state wrapper.", "Add the @State wrapper."),
            ("Use the at property decorator.", "Use the @property decorator."),
            ("Mark it with an at objc attribute.", "Mark it with an @objc attribute."),
        ])
    func attributes(heard: String, expected: String) {
        #expect(CodePatterns.apply(heard) == expected)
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
        ])
    func everydayEnglish(text: String) {
        #expect(CodePatterns.apply(text) == text)
    }
}
