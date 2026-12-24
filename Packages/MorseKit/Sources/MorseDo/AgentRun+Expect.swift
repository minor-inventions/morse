import Foundation

/// `done "summary" when "words"`: the planner says what will show once its steps worked, so a
/// `done` held back for a look ends the run on that look when Morse itself sees the words,
/// without another planner call. Words already on screen before the steps prove nothing.
struct Expectation: Equatable {
    let line: String
    let summary: String?
    let words: String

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

    /// Whether the window's title or a control's label or value holds the words (case aside),
    /// in a text that doesn't read as a failure ("not saved", "couldn't save"). A secure field's
    /// value is never read.
    static func shows(_ words: String, in sight: Sight) -> Bool {
        let texts = [sight.window] + sight.controls.flatMap { [$0.label, $0.secure ? nil : $0.value] }
        return texts.compactMap(\.self).contains { text in
            text.localizedCaseInsensitiveContains(words)
                && !failure.contains { text.localizedCaseInsensitiveContains($0) }
        }
    }

    /// Words that turn a match into a failure message.
    private static let failure = ["not ", "n't", "n’t", "fail", "error", "unable"]
}

extension AgentRun.State {
    /// Keeps a held `done … when "words"` whose words don't show yet, for the next look.
    mutating func expect(_ command: AgentCommand, line: String, on sight: Sight) {
        guard case .done(let summary) = command, let words = Expectation.words(in: line),
            !Expectation.shows(words, in: sight)
        else { return }
        expecting = Expectation(line: line, summary: summary, words: words)
    }

    /// On the look after a held `done … when`: runs that `done` when its words now show, as
    /// any `done` runs, and gives its summary. Otherwise the planner hears they didn't show.
    mutating func finishExpected(on sight: Sight) async throws -> String?? {
        guard let expected = expecting else { return nil }
        expecting = nil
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
