import Foundation
import MorseContext

package enum BrowserShortcut {
    case next, previous, find, first

    static let browsers: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser",
    ]

    struct Target: Sendable, Equatable {
        let app: FrontApp
        let focus: ScreenReader.Focus
    }

    package static func parse(_ text: String) -> Self? {
        let normalized = text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // Match explicit selection before stripping question marks or conversational prefixes.
        if normalized.hasPrefix("select ") {
            let instruction = normalized.last == "." ? normalized.dropLast() : normalized[...]
            switch instruction {
            case "select the next browser tab": return .next
            case "select the previous browser tab": return .previous
            case "select the first browser tab": return .first
            default: return nil
            }
        }
        let words =
            normalized
            .replacing(/[.!?]$/, with: "")
            .replacing(/^(?:(?:can|could) you )?(?:please )?/, with: "")
            .replacing(/,? please$/, with: "")
        if words.wholeMatch(of: /(?:(?:go|switch) to (?:the )?)?next tab/) != nil { return .next }
        if words.wholeMatch(of: /(?:(?:go|switch) to (?:the )?)?previous tab/) != nil { return .previous }
        if words.wholeMatch(of: /(?:(?:go|switch) to (?:the )?)?first tab/) != nil { return .first }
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
        case .first: KeyChord([.command], "1")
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
        guard shortcut != .first || id == "com.google.Chrome" else {
            run.trace?.browserBlocked()
            return .asked("First tab needs Google Chrome in front.", choices: [])
        }
        let reader = id == "com.apple.Safari" || id == "com.google.Chrome" ? run.observer as? any BrowserReading : nil
        let start = at
        let before = reader?.browserState(shortcut, target: target, baseline: nil)
        if reader != nil { run.trace?.browserRead(at: at, took: at - start) }
        try Task.checkCancellation()
        var tally = ReplyTally()
        let chord = shortcut.chord
        let line = PlannedLine.command(.press(chord), line: "press \(chord.written)")
        guard try await handle(line, on: sight, tally: &tally) == .next, RunReplies.current?.finishIfEmpty() != false
        else {
            run.trace?.browserBlocked()
            if tally.changed { return .done("Check the browser before trying again.") }
            return .asked("Check the browser focus and try again.", choices: [])
        }
        try Task.checkCancellation()
        let posted = at
        var outcome = BrowserOutcome.unknown
        if let before, let reader {
            // Give the browser a turn to process the key. Repeat only the read.
            for delay in [25, 55] {
                try await Task.sleep(for: .milliseconds(delay))
                let after = reader.browserState(shortcut, target: target, baseline: before)
                try Task.checkCancellation()
                outcome = before.outcome(shortcut, after: after)
                if outcome != .contradicted { break }
            }
        }
        if reader != nil { run.trace?.browserRead(at: at, took: at - posted, outcome: outcome) }
        if outcome == .confirmed {
            if shortcut == .first { return .done("The first tab is selected.") }
            if shortcut == .find { return .done("The Find field has focus.") }
            return .done(shortcut == .next ? "Switched to the next tab." : "Switched to the previous tab.")
        }
        return .done("Pressed \(chord.written).")
    }
}
