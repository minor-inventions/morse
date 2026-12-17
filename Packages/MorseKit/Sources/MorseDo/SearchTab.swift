import Foundation
import MorseContext

/// A web search with the browser's own search engine: ⌘T for a new tab, the words typed into
/// its address bar, then Return. Never in the tab the user has in front.
///
/// That Return is the one step the rules let go without the countdown a Return would otherwise
/// get, only in a `search` line's own steps (`GatedExecutor`), and only when all of these hold:
/// before Morse's ⌘T, Accessibility could read that no empty address bar had focus, so an
/// empty one after it is the new tab; the words can't be read as an address; and right before
/// the Return, the default browser's address bar has focus and holds just those words.
/// Anything else, and any ⌘T, typing and Return a planner writes itself, counts down as usual.
enum SearchTab {
    /// What a `search` line does: ⌘T, the words, Return.
    static func steps(_ words: String) -> (newTab: AgentCommand, typing: AgentCommand, enter: AgentCommand) {
        (.press(KeyChord([.command], "t")), .type(words), .press(KeyChord([], "return")))
    }

    /// Whether the search's Return goes without its countdown: `before` is the address bar just
    /// before ⌘T, `now` just before the Return.
    static func exempt(_ words: String, before: AddressBar, now: AddressBar) -> Bool {
        // An empty bar with focus before ⌘T, or no reading at all, can't show the tab is new.
        before != .holding("") && before != .unreadable && unmistakable(words) && now == .holding(words)
    }

    /// Words only: no line break of any kind, tab or other control character, which would act
    /// on its own.
    static func words(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty && !text.contains(where: \.isNewline)
            && !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// Words an address bar can't take for an address: two or more, each with a letter or a
    /// number, of letters, numbers, single spaces and plain marks. A Return on one word
    /// ("localhost", even padded with spaces) or anything with a dot of any script, a colon or a
    /// slash could open a page instead of searching, so those keep their countdown.
    static func unmistakable(_ words: String) -> Bool {
        let tokens = words.split(separator: " ", omittingEmptySubsequences: false)
        return tokens.count >= 2 && tokens.allSatisfy { $0.contains { $0.isLetter || $0.isNumber } }
            && words.allSatisfy { $0.isLetter || $0.isNumber || $0 == " " || "'-+?!&,\"".contains($0) }
    }

    /// Whether `ready` comes true within `time`, asked every 50 ms: a new tab takes a moment.
    static func opened(within time: Duration, _ ready: () async -> Bool) async throws -> Bool {
        let deadline = ContinuousClock.now + time
        while true {
            if await ready() { return true }
            guard ContinuousClock.now < deadline else { return false }
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}
