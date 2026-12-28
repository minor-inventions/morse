import Foundation
import MorseContext

package enum BrowserShortcut {
    case next, previous, find

    static let browsers: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser",
    ]

    struct Target: Sendable, Equatable {
        let app: FrontApp
        let focus: ScreenReader.Focus
    }

    package static func parse(_ text: String) -> Self? {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacing(/[.!?]$/, with: "")
            .replacing(/^(?:(?:can|could) you )?(?:please )?/, with: "")
            .replacing(/,? please$/, with: "")
        if words.wholeMatch(of: /(?:(?:go|switch) to (?:the )?)?next tab/) != nil { return .next }
        if words.wholeMatch(of: /(?:(?:go|switch) to (?:the )?)?previous tab/) != nil { return .previous }
        switch words {
        case "show the find bar", "open find in page", "open find bar", "open the find bar",
            "open the browser find bar", "find on page", "find on this page",
            "find in page":
            return .find
        default: return nil
        }
    }

    var chord: KeyChord {
        switch self {
        case .next: KeyChord([.control], "tab")
        case .previous: KeyChord([.control, .shift], "tab")
        case .find: KeyChord([.command], "f")
        }
    }
}

extension AgentRun.State {
    mutating func navigate(_ shortcut: BrowserShortcut) async throws -> AgentRun.Ending {
        try Task.checkCancellation()
        let sight = try await run.observer.observeBrowser()
        try Task.checkCancellation()
        guard let target = sight.browser, let id = target.app.bundleID, BrowserShortcut.browsers.contains(id),
            let pid = target.app.pid, pid == sight.pid, sight.front == nil, !target.focus.secure,
            let frame = target.focus.window, !frame.isEmpty, frame == sight.windowFrame
        else {
            run.trace?.browserBlocked()
            return .asked("Bring a supported browser to the front and try again.", choices: [])
        }
        var tally = ReplyTally()
        let chord = shortcut.chord
        let line = PlannedLine.command(.press(chord), line: "press \(chord.written)")
        guard try await handle(line, on: sight, tally: &tally) == .next, RunReplies.current?.finishIfEmpty() != false
        else {
            run.trace?.browserBlocked()
            if tally.changed { return .done("Check the browser before trying again.") }
            return .asked("Check the browser focus and try again.", choices: [])
        }
        return .done("Pressed \(chord.written).")
    }
}
