import Foundation
import Synchronization

/// A web search with the browser's own search engine: ⌘T for a new tab, the words typed into
/// its address bar, then Return. Never in the tab the user has in front.
///
/// That Return is the one step the rules let go without a countdown that a typed Return would
/// otherwise get, and only when all three hold: Morse itself pressed ⌘T in that app earlier in
/// this run; the only step since typed the search words (no return, tab or other key); and right
/// before the Return, Accessibility says what has focus is a text field in the window's own bar,
/// not in a web page. Anything else counts down as before.
final class SearchTab: Sendable {
    enum Stage: Equatable {
        /// ⌘T went to the app with this process.
        case opened(Int32)
        /// Then the search words were typed there, and nothing else.
        case typed(Int32)
    }

    private let stage = Mutex<Stage?>(nil)

    /// What a `search` line does, step by step.
    static func steps(_ words: String) -> [AgentCommand] {
        [.press(KeyChord([.command], "t")), .type(words), .press(KeyChord([], "return"))]
    }

    /// Whether `command` is the Return that ends this run's own search, so far: the gate still
    /// has to see the address bar focused.
    func ends(_ command: AgentCommand, pid: Int32?) -> Bool {
        guard case .press(let chord) = command, chord.written == "return", let pid else { return false }
        return stage.withLock { $0 } == .typed(pid)
    }

    /// After `command` ran in the app with `pid`: anything outside ⌘T, then the words, ends it.
    func ran(_ command: AgentCommand, pid: Int32?) {
        stage.withLock { stage in
            switch command {
            case .wait: break
            case .press(let chord) where chord.written == "cmd+t": stage = pid.map { .opened($0) }
            case .type(let text):
                if let pid, stage == .opened(pid), Self.words(text) { stage = .typed(pid) } else { stage = nil }
            default: stage = nil
            }
        }
    }

    /// A step that failed or was stopped: no Return goes without its countdown after it.
    func reset() {
        stage.withLock { $0 = nil }
    }

    /// Words only: no return, tab or other control character, which would act on its own.
    static func words(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty
            && !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}
