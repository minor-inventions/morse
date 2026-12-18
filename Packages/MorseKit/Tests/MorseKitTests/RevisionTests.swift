import Foundation
import Testing

@testable import MorseContext
@testable import MorseDictation
@testable import MorseSpeech

@Suite struct RevisionTests {
    @Test("An edit records its source and the span it wrote; earlier spans move with the text")
    func spansMove() {
        var revision = Revision("abc def")
        revision.apply([Edit(range: 4..<7, replacement: "DEF")], as: "first")
        revision.apply([Edit(range: 0..<0, replacement: ">> ")], as: "second")
        #expect(revision.text == ">> abc DEF")
        #expect(revision.changes == [Change(source: "first", range: 7..<10), Change(source: "second", range: 0..<3)])
        #expect(revision.counts == ["first": 1, "second": 1])
    }

    @Test("Edits are trimmed to what changes, and never write inside a protected span")
    func protectedSpans() {
        let list = WordList(parsing: "local host -> localhost")
        var revision = list.revise("open local host 3000 now")
        #expect(revision.text == "open localhost 3000 now")
        #expect(revision.changes == [Change(source: "words", range: 5..<14)])
        // Writes only the ":", which is outside "localhost", so it's kept.
        let applied = revision.apply(
            [Edit(range: 5..<19, replacement: "localhost:3000")], as: "ports", protecting: ["words"])
        #expect(applied == 1)
        #expect(revision.text == "open localhost:3000 now")
        #expect(revision.changes.last == Change(source: "ports", range: 14..<15))
        // Rewriting "localhost" itself isn't.
        let refused = revision.apply(
            [Edit(range: 5..<14, replacement: "LOCALHOST")], as: "shout", protecting: ["words"])
        #expect(refused == 0)
        #expect(revision.text == "open localhost:3000 now")
    }

    @Test(
        "Front apps sort into places by bundle ID; anything unknown is prose",
        arguments: [
            ("com.apple.Terminal", Place.terminal), ("com.mitchellh.ghostty", .terminal),
            ("com.googlecode.iterm2", .terminal), ("com.microsoft.VSCode", .codeEditor),
            ("com.todesktop.230313mzl4w4u92", .codeEditor), ("com.jetbrains.pycharm", .codeEditor),
            ("com.apple.dt.Xcode", .codeEditor), ("com.anthropic.claudefordesktop", .aiChat),
            ("com.openai.chat", .aiChat), ("com.apple.Notes", .prose), ("com.apple.Safari", .prose),
            ("com.tinyspeck.slackmacgap", .prose), ("", .prose),
        ])
    func places(bundleID: String, place: Place) {
        #expect(Place(FrontApp(name: "App", bundleID: bundleID)) == place)
    }

    @Test("No app, or no bundle ID, is prose; terminals are where Claude Code is looked for")
    func unknownApps() {
        #expect(Place(nil) == .prose)
        #expect(Place(FrontApp(name: "Odd", bundleID: nil)) == .prose)
        #expect(ClaudeCodeFinder.isTerminal(FrontApp(name: "Terminal", bundleID: "com.apple.Terminal")))
        #expect(!ClaudeCodeFinder.isTerminal(FrontApp(name: "Code", bundleID: "com.microsoft.VSCode")))
    }
}
