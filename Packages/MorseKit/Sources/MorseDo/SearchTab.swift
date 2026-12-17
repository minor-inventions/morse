import Foundation
import Synchronization

/// A web search with the browser's own search engine: ⌘T for a new tab, the words typed into
/// its address bar, then Return. Never in the tab the user has in front.
///
/// That Return is the one step the rules let go without the countdown a Return would otherwise
/// get, and only when all three hold: Morse itself pressed ⌘T in that app earlier in this run,
/// when an empty address bar didn't already have focus there; the only step since typed the
/// search words (no return, tab or other key, and words that can't be read as an address); and
/// right before the Return, that app is the default browser,
/// its address bar has focus (a text field in the window's toolbar, not in a web page or a
/// sheet) and holds just those words. Anything else counts down as before.
final class SearchTab: Sendable {
    enum Stage: Equatable {
        /// ⌘T went to the app with this process.
        case opened(Int32)
        /// Then these search words were typed there, and nothing else.
        case typed(Int32, String)
    }

    private let stage = Mutex<Stage?>(nil)

    /// What a `search` line does, step by step.
    static func steps(_ words: String) -> [AgentCommand] {
        [.press(KeyChord([.command], "t")), .type(words), .press(KeyChord([], "return"))]
    }

    /// The words typed when `command` is the Return that ends this run's own search, so far:
    /// the gate still has to see them in the address bar.
    func ends(_ command: AgentCommand, pid: Int32) -> String? {
        guard case .press(let chord) = command, chord.written == "return",
            case .typed(pid, let words)? = stage.withLock({ $0 })
        else { return nil }
        return words
    }

    /// After `command` ran in the app with `pid`: anything outside ⌘T, then the words, ends it.
    /// `fresh`: before that ⌘T, the app had no empty address bar with focus, so an empty one
    /// after it shows the tab is new.
    func ran(_ command: AgentCommand, pid: Int32?, fresh: Bool = true) {
        stage.withLock { stage in
            switch command {
            case .wait: break
            case .press(let chord) where chord.written == "cmd+t": stage = fresh ? pid.map { .opened($0) } : nil
            case .type(let text):
                if let pid, stage == .opened(pid), Self.words(text) { stage = .typed(pid, text) } else { stage = nil }
            default: stage = nil
            }
        }
    }

    /// A step that failed or was stopped: no Return goes without its countdown after it.
    func reset() {
        stage.withLock { $0 = nil }
    }

    /// Words only: no line break of any kind, tab or other control character, which would act
    /// on its own.
    static func words(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty && !text.contains(where: \.isNewline)
            && !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// Words an address bar can't take for an address: two or more, of letters, numbers and
    /// plain marks. A Return on one word ("localhost") or anything with a dot of any script, a
    /// colon or a slash could open a page instead of searching, so those keep their countdown.
    static func unmistakable(_ words: String) -> Bool {
        words.contains(" ")
            && words.allSatisfy { $0.isLetter || $0.isNumber || $0 == " " || "'-+?!&,\"".contains($0) }
    }

    static func isNewTab(_ command: AgentCommand) -> Bool {
        if case .press(let chord) = command { chord.written == "cmd+t" } else { false }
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
