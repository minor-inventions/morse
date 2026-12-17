import Foundation
import MorseContext

/// A web search with the browser's own search engine: ⌘T for a new tab, the words typed into
/// its address bar, then Return, each through the gate (`GatedExecutor`). Never in the tab the
/// user has in front.
enum SearchTab {
    /// What a `search` line does: ⌘T, the words, Return.
    static func steps(_ words: String) -> (newTab: AgentCommand, typing: AgentCommand, enter: AgentCommand) {
        (.press(KeyChord([.command], "t")), .type(words), .press(KeyChord([], "return")))
    }

    /// Words only: no line break of any kind, tab or other control character, which would act
    /// on its own.
    static func words(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty && !text.contains(where: \.isNewline)
            && !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// Whether `ready` comes true within `time`, asked every 50 ms: a new tab takes a moment. A
    /// reading that comes back after the deadline doesn't count.
    static func opened(within time: Duration, _ ready: () async -> Bool) async throws -> Bool {
        let deadline = ContinuousClock.now + time
        while ContinuousClock.now < deadline {
            if await ready(), ContinuousClock.now <= deadline { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}
