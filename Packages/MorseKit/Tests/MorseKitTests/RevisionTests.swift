import Foundation
import MorseText
import Testing

@testable import MorseContext
@testable import MorseDictation

@Suite struct RevisionTests {
    @Test("Replacing one emoji with another that starts the same keeps both halves")
    func emoji() {
        var revision = Revision("say 😀 ok")
        revision.apply([Edit(range: 4..<6, replacement: "😁")], as: "rule")
        #expect(revision.text == "say 😁 ok")
        #expect(revision.changes == [Change(source: "rule", range: 4..<6)])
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
