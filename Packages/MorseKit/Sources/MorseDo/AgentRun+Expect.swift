import Foundation

/// `done "summary" when "words"`: the planner says what will show once its steps worked, so a
/// `done` held back for a look ends the run on that look when Morse itself sees the words,
/// without another planner call. Words already on screen before the steps prove nothing.
struct Expectation: Equatable {
    let line: String
    let summary: String?
    let words: String

    /// Titles can change on success. Compare local identifiers instead, without keeping the screen.
    let app: String?
    let pid: Int32?
    let windowID: Int?

    /// The words a `done` line says will show, or nil: at least 3 letters, after `when`.
    static func words(in line: String) -> String? {
        guard let tokens = try? Token.split(line), case .word(let first)? = tokens.first,
            first.lowercased() == "done"
        else { return nil }
        var arguments = Arguments(tokens.dropFirst())
        _ = arguments.optionalQuoted()
        guard arguments.optionalWord()?.lowercased() == "when", let words = arguments.optionalQuoted(),
            words.filter(\.isLetter).count >= 3
        else { return nil }
        return words
    }

    func matchesTarget(_ sight: Sight) -> Bool {
        !sight.stillLoading && sight.app == app && sight.pid == pid && sight.settleWindow?.id == windowID
    }

    /// A field can contain arbitrary prose or a URL. Require its actual value, not a fragment.
    static func shows(_ words: String, in sight: Sight) -> Bool {
        let expected = words.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !expected.isEmpty else { return false }
        if let title = sight.window, confirms(expected, in: title) { return true }
        return sight.controls.contains { control in
            guard !control.secure else { return false }
            // A label like "Saved" can name an unchecked option. Prefer the state when present.
            guard let value = control.value, !value.isEmpty else {
                return control.label.map { confirms(expected, in: $0) } ?? false
            }
            return value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == expected
                && !uncertain(expected)
        }
    }

    /// Match a complete status, allowing a title detail ("Draft saved: Ada") and common
    /// forms of the planner's "saved" example. Leave surrounding prose to the planner.
    private static func confirms(_ expected: String, in text: String) -> Bool {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard message.contains(expected), !uncertain(message) else { return false }
        if message == expected || message == expected + "." || message == expected + "!" { return true }
        let status = message.components(separatedBy: ": ")[0].components(separatedBy: " — ")[0]
        let phrase = status.last == "." || status.last == "!" ? String(status.dropLast()) : status
        if phrase == expected { return true }
        return expected == "saved"
            && ["draft saved", "changes saved", "all changes saved", "successfully saved", "saved successfully"]
                .contains(phrase)
    }

    private static func uncertain(_ message: String) -> Bool {
        if ["n't", "n’t", "fail", "error", "?", "…", "..."].contains(where: { message.contains($0) }) {
            return true
        }
        return message.split(whereSeparator: { !$0.isLetter }).contains {
            ["no", "not", "never", "unable", "unsaved", "pending", "waiting", "queued"].contains($0)
        }
    }
}

extension AgentRun.State {
    /// Keeps a held `done … when "words"` whose words don't show yet, for the next look.
    mutating func expect(_ command: AgentCommand, line: String, on sight: Sight) {
        guard case .done(let summary) = command, let words = Expectation.words(in: line),
            !Expectation.shows(words, in: sight)
        else { return }
        expecting = Expectation(
            line: line, summary: summary, words: words, app: sight.app, pid: sight.pid, windowID: sight.settleWindow?.id
        )
    }

    /// On the look after a held `done … when`: runs that `done` when its words now show, as
    /// any `done` runs, and gives its summary. Otherwise the planner hears they didn't show.
    mutating func finishExpected(on sight: Sight) async throws -> String?? {
        guard let expected = expecting else { return nil }
        expecting = nil
        guard expected.matchesTarget(sight) else {
            remember("(Morse couldn't verify completion on the same settled window; check the new screen)")
            return nil
        }
        guard Expectation.shows(expected.words, in: sight) else {
            remember("(Morse looked for \(PlannerPrompt.quoted(expected.words)) and didn't see it)")
            return nil
        }
        var tally = ReplyTally()
        let line = PlannedLine.command(.done(expected.summary), line: expected.line)
        guard case .finished(let summary) = try await handle(line, on: sight, tally: &tally) else { return nil }
        return .some(summary)
    }
}

extension AgentRun.State {
    /// A later status message or planner reply cannot settle a possibly delivered write.
    mutating func stopAfterWrite(_ command: AgentCommand, on sight: Sight) {
        switch command {
        case .typeInto: break
        case .drag, .double, .click:
            guard !run.executor.reachesBehind else { return }
        case .pressControl(let number) where sight.control(number)?.role == "checkbox": break
        default: return
        }
        expecting = nil
        uncheckedWrite = true
    }
}
