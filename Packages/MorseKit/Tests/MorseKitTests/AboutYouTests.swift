import Foundation
import Testing

@testable import MorseShell

@Suite("What Morse may remember about the user")
struct AboutYouTests {
    private let folder = TestFolder()

    @Test("Unasked, a fact has to rest on the user's own words")
    func ownWords() {
        #expect(AboutYou.mayKeep("Lives in Porto", from: "I live in Porto, any good cafes?", spoken: false))
        #expect(!AboutYou.mayKeep("Works at Acme", from: "Summarize this page", spoken: false))
        #expect(!AboutYou.mayKeep("Prefers", from: "I prefer it", spoken: false))
    }

    @Test(
        "Sensitive things only when asked",
        arguments: [
            "Has diabetes", "Is Catholic", "Voted Green", "Salary is 90k", "Is allergic to nuts", "Was arrested",
        ])
    func sensitive(fact: String) {
        #expect(!AboutYou.mayKeep(fact, from: "By the way, " + fact, spoken: false))
        #expect(AboutYou.mayKeep(fact, from: "Remember this about me: " + fact, spoken: false))
    }

    @Test(
        "Secrets never, even when asked",
        arguments: ["Password is hunter2", "Card 4242 4242 4242 4242", "Uses key sk-abc123456789", "SSN 123-45-6789"])
    func secret(fact: String) {
        #expect(!AboutYou.mayKeep(fact, from: "Remember my " + fact, spoken: false))
    }

    @Test(
        "ID numbers never, however they're written or labelled",
        arguments: [
            ("Passport number is 123456789", "Remember my passport number is 123456789"),
            ("Document number X 1234 567", "Remember my passport is X 1234 567"),
            ("Driver's license D1234567", "Remember my driver's license is D1234567"),
            ("National ID 12 34 56 78", "Don't forget my national ID 12 34 56 78"),
            ("123-45-6789", "Remember 123-45-6789"),
            ("Bank account 00123456", "Remember my bank account 00123456"),
        ])
    func identifiers(fact: String, request: String) {
        #expect(!AboutYou.mayKeep(fact, from: request, spoken: false))
    }

    @Test("Ordinary numbers may be kept")
    func numbers() {
        #expect(AboutYou.mayKeep("Born in 1990", from: "Remember I was born in 1990", spoken: false))
        #expect(
            AboutYou.mayKeep("Has had a passport since 2010", from: "Remember I got a passport in 2010", spoken: false))
    }

    @Test("A late proposal doesn't delete a fact the user has edited since")
    func editedMeanwhile() {
        var about = AboutYou()
        let seen = about.apply(.init(added: [.init(text: "Lives in Porto")])).added
        about.edit(seen[0].id, to: "Lives in Braga")
        #expect(about.apply(.init(removed: seen)).isEmpty)
        #expect(about.facts.map(\.text) == ["Lives in Braga"])
    }

    @Test("A spoken request keeps only what was asked for")
    func spoken() {
        #expect(!AboutYou.mayKeep("Lives in Porto", from: "I live in Porto, any good cafes?", spoken: true))
        #expect(AboutYou.mayKeep("Lives in Porto", from: "Remember that I live in Porto", spoken: true))
    }

    @Test("A change reports what happened, and undo restores it")
    func changes() {
        var about = AboutYou()
        let first = about.apply(.init(added: [.init(text: " Lives  in\nPorto ")]))
        #expect(about.facts.map(\.text) == ["Lives in Porto"])
        #expect(about.apply(.init(added: [.init(text: "lives in porto")])).isEmpty)
        let moved = about.apply(.init(added: [.init(text: "Lives in Lisbon")], removed: first.added))
        #expect(about.facts.map(\.text) == ["Lives in Lisbon"])
        about.undo(moved)
        #expect(about.facts.map(\.text) == ["Lives in Porto"])
        about.edit(about.facts[0].id, to: "Lives in Braga")
        #expect(about.facts.map(\.text) == ["Lives in Braga"])
        about.edit(about.facts[0].id, to: " ")
        #expect(about.facts.isEmpty)
    }

    @Test("The list has a limit, and a line has a length")
    func limits() {
        var about = AboutYou()
        for i in 0...AboutYou.most { _ = about.apply(.init(added: [.init(text: "Fact \(i)")])) }
        #expect(about.facts.count == AboutYou.most)
        #expect(AboutYou.tidy(String(repeating: "a", count: 900))?.count == AboutYou.longest)
    }

    @Test("The list is a file only the user can read, gone when empty")
    func file() throws {
        let file = AboutYouFile(url: folder.url.appendingPathComponent("Morse/about-you.json"))
        var about = AboutYou()
        _ = about.apply(.init(added: [.init(text: "Lives in Porto")]))
        try file.save(about)
        #expect(file.load() == about)
        let mode = try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        try file.save(AboutYou())
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        #expect(file.load().facts.isEmpty)
    }
}
