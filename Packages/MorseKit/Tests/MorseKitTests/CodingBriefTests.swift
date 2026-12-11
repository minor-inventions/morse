import Foundation
import MorseCore
import Testing

@Suite("Local coding brief")
struct CodingBriefTests {
    private func entry(_ text: String, answer: String? = nil) -> RecentDictations.Entry {
        .init(id: 1, text: text, app: "Code", bundleID: nil, date: .now, answer: answer)
    }

    @Test("Use only the selected dictation, leaving unlabeled text and uncertainty alone")
    func selectedOnly() {
        let text = "Maybe use API_KEY? I'm not sure.\n  echo 'Goal: keep this'  "
        var recent = RecentDictations()
        recent.add(text, app: "Terminal")
        recent.add("Deploy now.", app: "Code")
        #expect(CodingBrief.draft(for: recent.entries[1]) == text)
        #expect(CodingBrief.draft(for: entry("Question?", answer: "Deploy now.")) == nil)
    }

    @Test("Only explicit section labels become headings, in order, with no invented criteria")
    func explicitLabels() {
        let source = """
            Maybe tomorrow. Goal: Try AppModel.swift. Constraints: Don't rename API_KEY or items[0].
            Done when: Run ./check --dry-run --dry-run.
            Open questions: Should we? Maybe not.
            """
        let expected = """
            Maybe tomorrow.

            Goal:
            Try AppModel.swift.

            Constraints:
            Don't rename API_KEY or items[0].

            Done when:
            Run ./check --dry-run --dry-run.

            Open questions:
            Should we? Maybe not.
            """
        #expect(CodingBrief.draft(for: entry(source)) == expected)
    }

    @Test("Empty sections disappear, repeated labels and indented continuations stay")
    func emptySections() {
        let source = "goal: \nConstraints: Never publish.\nConstraints:\n    keep(foo)\nDone when:\nQuestions:"
        #expect(CodingBrief.draft(for: entry(source)) == "Constraints:\nNever publish.\n\nConstraints:\n    keep(foo)")
        #expect(CodingBrief.draft(for: entry("Goal:\nOpen questions:")) == "")
        #expect(
            CodingBrief.draft(for: entry("Goal: Constraints: Never publish. Questions:"))
                == "Constraints:\nNever publish.")
    }

    @Test(
        "Leave labels inside literal commands and code alone",
        arguments: [
            "Run echo \"status. Goal: literal\" --dry-run",
            "Keep this patch.\n```text\nGoal: literal\nConstraints:\n```",
            "Try `printf 'why? Questions: none'`.",
            "Use Goal: as a key, then open Questions.swift.",
        ])
    func literals(_ text: String) {
        #expect(CodingBrief.draft(for: entry(text)) == text)
    }
}
