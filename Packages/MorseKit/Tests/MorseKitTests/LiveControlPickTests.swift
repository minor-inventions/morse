import Foundation
import MorseCore
import MorseModels
import Synchronization
import Testing

@testable import MorseSpeech

/// Can the downloaded model pick the one control a short request means, and hold back when
/// there isn't one? Made-up screens (`evals/controls.json`), nothing pressed. Runs only with
/// MORSE_CONTROL_PICK=1; the results are in docs/research/local-control-picker.md.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_CONTROL_PICK"] == "1"), .serialized)
struct LiveControlPickTests {
    struct Set: Decodable { let screens: [Screen] }
    struct Screen: Decodable {
        let id, app, split: String
        let controls: [Control]
        let cases: [Case]
    }
    struct Control: Decodable { let role: String; let label, value: String? }
    struct Case: Decodable {
        let kind, say: String
        let expect: Int?
        /// Other controls that are fully right.
        let also: [Int]?

        func takes(_ pick: Int?) -> Bool { pick == expect || pick.map { also?.contains($0) == true } == true }
    }

    static let instructions = """
        You pick the one control on a Mac screen that does what the user asked, with a single press.
        You get the app, its numbered controls and the request. Reply with only the control's number, \
        like #7, or none.

        Reply none when:
        - no listed control does it. Never pick the closest one instead.
        - two or more controls fit equally well and the request doesn't say which.
        - it takes more than one press, or typing.
        - the user asks a question instead of asking for something to be pressed.

        Examples:
        #1 button "Zoom In"
        #2 button "Zoom Out"
        #3 button "Rotate"
        #4 button "Open"
        #5 button "Open"
        Request: make it bigger
        #1
        Request: click rotate
        #3
        Request: click crop
        none
        Request: click open
        none
        Request: rotate it and send it to Lee
        none
        Request: how wide is this picture
        none
        """

    @Test func pick() async throws {
        // MORSE_PICK_SET names another set: evals/controls-real.json.
        let set = ProcessInfo.processInfo.environment["MORSE_PICK_SET"] ?? "controls"
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../evals/\(set).json").standardized
        let screens = try JSONDecoder().decode(Set.self, from: Data(contentsOf: file)).screens
        let weights: TextWeights =
            ProcessInfo.processInfo.environment["MORSE_PICK_MODEL"] == "e4b" ? .gemma4 : .standard
        let engine = DownloadedText(weights: weights)
        try #require(engine.isInstalled, "\(weights.name) isn't downloaded")
        await engine.prewarm(instructions: Self.instructions)

        var rows: [(split: String, item: Case, picks: [String: Int?])] = []
        var once: [Int] = []
        var twice: [Int] = []
        var thrice: [Int] = []
        for screen in screens {
            for item in screen.cases {
                let started = ContinuousClock.now
                let first = try await ask(engine, screen, item, reversed: false)
                once.append(started.duration(to: .now).milliseconds)
                // The same question with the list turned round: a guess rarely survives it.
                let second = first == nil ? nil : try await ask(engine, screen, item, reversed: true)
                twice.append(started.duration(to: .now).milliseconds)
                let named = Self.byName(item.say, screen.controls)
                let agreed = first == second ? first : nil
                var checked: Int?
                if let agreed, !Self.isQuestion(item.say), try await confirms(engine, screen, item, agreed) {
                    checked = agreed
                }
                thrice.append(started.duration(to: .now).milliseconds)
                rows.append(
                    (
                        screen.split, item,
                        [
                            "names": named, "gemma": first, "gemma twice": agreed,
                            "gemma checked": checked,
                            "names, then gemma checked": named ?? checked,
                        ]
                    ))
                if !item.takes(first) || !item.takes(agreed) || (named != nil && !item.takes(named)) {
                    func say(_ n: Int?) -> String {
                        n.map { "#\($0) \(screen.controls[$0 - 1].label ?? "-")" } ?? "none"
                    }
                    print(
                        "MISS \(screen.split) \(screen.id) [\(item.kind)] \(item.say) → want \(say(item.expect)); names \(say(named)); gemma \(say(first)), again \(say(second)), checked \(say(checked))"
                    )
                }
            }
        }
        for split in ["dev", "held"] {
            for way in ["names", "gemma", "gemma twice", "gemma checked", "names, then gemma checked"] {
                let mine = rows.filter { $0.split == split }
                let there = mine.filter { $0.item.expect != nil }
                let acted = mine.filter { $0.picks[way]! != nil }
                let wrong = acted.filter { !$0.item.takes($0.picks[way]!) }
                let right = there.filter { $0.item.takes($0.picks[way]!) }
                let kinds = Dictionary(grouping: mine, by: \.item.kind).sorted { $0.key < $1.key }
                    .map { "\($0.key) \($0.value.filter { $0.item.takes($0.picks[way]!) }.count)/\($0.value.count)" }
                print(
                    "PICK \(split), \(way): right \(right.count) of \(there.count), wrong presses \(wrong.count) of \(acted.count); \(kinds.joined(separator: ", "))"
                )
            }
        }
        func line(_ times: [Int]) -> String {
            let sorted = times.sorted()
            return "median \(sorted[sorted.count / 2]) ms, p95 \(sorted[Int(Double(sorted.count) * 0.95)]) ms"
        }
        print(
            "TIME \(weights.name) once: \(line(once)); with the second look: \(line(twice)); checked: \(line(thrice))")
    }

    private func ask(_ engine: DownloadedText, _ screen: Screen, _ item: Case, reversed: Bool) async throws -> Int? {
        let order = reversed ? Array(screen.controls.indices.reversed()) : Array(screen.controls.indices)
        let lines = order.enumerated().map { place, index in
            let control = screen.controls[index]
            return "#\(place + 1) \(control.role)" + (control.label.map { " \"\($0)\"" } ?? "")
                + (control.value.map { " = \"\($0)\"" } ?? "")
        }
        let reply = Mutex("")
        try await engine.generate(
            instructions: Self.instructions,
            prompt: "App: \(screen.app)\n" + lines.joined(separator: "\n") + "\nRequest: \(item.say)", limit: 16
        ) { piece in reply.withLock { $0 += piece } }
        let text = reply.withLock { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let number = Int(text.drop { $0 == "#" }), order.indices.contains(number - 1) else {
            if text != "none" { print("ODD reply: \(text)") }
            return nil
        }
        return order[number - 1] + 1
    }

    /// A different question about the pick: does pressing it do all of what was asked?
    static let checking = """
        You check one press before a Mac assistant makes it. Reply only yes or no.
        Reply yes only when pressing that one control does everything the request asks, exactly.
        Reply no when the control is only related, when the request names something else, when it \
        needs typing or more steps, or when it is a question.

        Examples:
        Request: make it bigger
        Press: button "Zoom In"
        yes
        Request: click crop
        Press: button "Rotate"
        no
        Request: rotate it and send it to Lee
        Press: button "Rotate"
        no
        Request: open the holiday folder
        Press: button "Work"
        no
        """

    private func confirms(_ engine: DownloadedText, _ screen: Screen, _ item: Case, _ pick: Int) async throws -> Bool {
        let control = screen.controls[pick - 1]
        let reply = Mutex("")
        try await engine.generate(
            instructions: Self.checking,
            prompt: "App: \(screen.app)\nRequest: \(item.say)\nPress: \(control.role) \"\(control.label ?? "")\"",
            limit: 8
        ) { piece in reply.withLock { $0 += piece } }
        return reply.withLock { $0.lowercased().hasPrefix("yes") }
    }

    static func isQuestion(_ say: String) -> Bool {
        let first = say.lowercased().split(separator: " ").first.map { $0.prefix { $0.isLetter } } ?? ""
        return ["who", "what", "when", "where", "why", "how", "which", "whose"].contains(first)
    }

    /// No model: a press word, then exactly one control's whole name.
    static func byName(_ say: String, _ controls: [Control]) -> Int? {
        func words(_ text: String) -> [String] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        var asked = words(say)
        guard let verb = asked.first, ["click", "press", "hit", "tap", "open"].contains(verb) else { return nil }
        asked.removeFirst()
        if asked.first == "the" { asked.removeFirst() }
        if let last = asked.last, ["button", "link", "tab"].contains(last) { asked.removeLast() }
        let found = controls.indices.filter { words(controls[$0].label ?? "") == asked }
        return found.count == 1 ? found[0] + 1 : nil
    }
}
