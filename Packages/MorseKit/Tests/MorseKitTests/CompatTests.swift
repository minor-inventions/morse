import Foundation
import Testing

@testable import MorseContext
@testable import MorseDictation
@testable import MorseShell
@testable import MorseSpeech

/// The apps in docs/qa/compat-matrix.md, by the bundle ID each one really reports on a
/// Mac today, and where Morse should sort it. When an app changes its ID (ChatGPT did, #81),
/// the row here and the matrix change together.
@Suite("App compatibility: where each app is sorted")
struct CompatTests {
    @Test(
        "Every app in the matrix is sorted where the matrix says",
        arguments: [
            // Prose: rules off, cleanup asks for finished sentences.
            ("Slack", "com.tinyspeck.slackmacgap", Place.prose),
            ("Notes", "com.apple.Notes", .prose),
            ("Mail", "com.apple.mail", .prose),
            ("Messages", "com.apple.MobileSMS", .prose),
            ("Safari", "com.apple.Safari", .prose),
            ("Chrome", "com.google.Chrome", .prose),
            ("Notion", "notion.id", .prose),
            ("Linear", "com.linear", .prose),
            ("TextEdit", "com.apple.TextEdit", .prose),
            // Code editors.
            ("VS Code", "com.microsoft.VSCode", .codeEditor),
            ("Cursor", "com.todesktop.230313mzl4w4u92", .codeEditor),
            ("Xcode", "com.apple.dt.Xcode", .codeEditor),
            // Terminals, where Claude Code is looked for.
            ("Terminal", "com.apple.Terminal", .terminal),
            ("iTerm2", "com.googlecode.iterm2", .terminal),
            ("Ghostty", "com.mitchellh.ghostty", .terminal),
            // AI chat apps.
            ("Claude", "com.anthropic.claudefordesktop", .aiChat),
            ("ChatGPT", "com.openai.codex", .aiChat),
            ("ChatGPT (before late 2026)", "com.openai.chat", .aiChat),
        ])
    func matrix(app: String, bundleID: String, place: Place) {
        #expect(Place(FrontApp(name: app, bundleID: bundleID)) == place, "\(app)")
    }

    /// Web apps inside a browser are sorted by the browser: claude.ai and chatgpt.com in
    /// Chrome are prose, like Google Docs. Known limit, listed in the matrix.
    @Test("Web chats in a browser count as prose")
    func webChats() {
        #expect(Place(FrontApp(name: "Google Chrome", bundleID: "com.google.Chrome")) == .prose)
    }

    /// Claude Code is only looked for in terminals. In VS Code's or Cursor's own terminal
    /// the place is still a code editor (rules on), but no project words. Known limit.
    @Test("Claude Code is looked for in terminals only")
    func claudeCodeInTerminalsOnly() {
        for terminal in ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty"] {
            #expect(ClaudeCodeFinder.isTerminal(FrontApp(name: "T", bundleID: terminal)))
        }
        for editor in ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"] {
            #expect(!ClaudeCodeFinder.isTerminal(FrontApp(name: "E", bundleID: editor)))
        }
    }

    /// Password fields and secure input keep a dictation out of the list and history.
    @Test("A password field or secure input keeps a dictation out of history")
    func secureFieldSkip() {
        #expect(!HistoryRule.mayKeep(historyOn: true, secureInput: false, passwordField: true))
        #expect(!HistoryRule.mayKeep(historyOn: true, secureInput: true, passwordField: false))
        #expect(!HistoryRule.mayList(secureInput: false, passwordField: true))
        #expect(!HistoryRule.mayList(secureInput: true, passwordField: false))
        #expect(HistoryRule.mayKeep(historyOn: true, secureInput: false, passwordField: false))
    }
}
