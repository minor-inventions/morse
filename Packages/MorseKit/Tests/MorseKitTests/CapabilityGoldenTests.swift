import CoreGraphics
import Foundation
import Testing

@testable import MorseAgent
@testable import MorseModels
@testable import MorseOverlay

/// Moving marks, the board and the canvas into the capability registry (ADR 0038, stage 1)
/// changed nothing the brain sees or Morse reads: the prompts and the parsed replies here were
/// recorded from the code before the move. `MORSE_RECORD_GOLDEN=1 just test --filter
/// CapabilityGolden` records them again, only when a prompt or the parser changes on purpose.
@Suite struct CapabilityGoldenTests {
    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("evals/assistant")
    static let recording = ProcessInfo.processInfo.environment["MORSE_RECORD_GOLDEN"] == "1"

    /// What every kind of turn is told today, by name.
    static func prompts() -> [(String, String)] {
        [
            ("local", AssistantPrompt.prompt(Question(text: "", capabilities: .standard(cloud: false)))),
            ("cloud", AssistantPrompt.prompt(Question(text: "", capabilities: .standard(cloud: true)))),
            (
                "cloud-panel",
                AssistantPrompt.prompt(
                    Question(text: "", capabilities: .standard(cloud: true), page: CGSize(width: 712, height: 468)))
            ),
        ]
    }

    @Test("Each kind of turn is told the same bytes as before the registry")
    func samePrompts() throws {
        for (name, prompt) in Self.prompts() {
            let file = Self.folder.appendingPathComponent("prompt-\(name).txt")
            if Self.recording { try prompt.write(to: file, atomically: true, encoding: .utf8) }
            let before = try String(contentsOf: file, encoding: .utf8)
            #expect(prompt == before, "prompt-\(name).txt")
        }
    }

    struct Reply: Decodable {
        var from: String
        var text: String
    }

    /// One reply, streamed in small pieces, as everything Morse read out of it.
    static func read(_ text: String) -> String {
        var cutter = MarkedSentences(firstClause: true)
        var lines: [String] = []
        var piece = ""
        func take(_ sentences: [MarkedSentences.Sentence]) {
            if let title = cutter.takeCanvas() { lines.append("canvas: \(title)") }
            let page = cutter.takePage()
            if !page.isEmpty { lines.append("page: \(page)") }
            for sentence in sentences {
                lines.append("said: \(sentence.text)")
                for mark in sentence.marks { lines.append("  mark: \(mark)") }
                for visual in sentence.visuals { lines.append("  tag: \(visual)") }
            }
        }
        for character in text {
            piece.append(character)
            if piece.count == 7 {
                take(cutter.add(piece))
                piece = ""
            }
        }
        if !piece.isEmpty { take(cutter.add(piece)) }
        take(cutter.finish())
        lines.append("dropped: \(cutter.dropped)")
        return lines.joined(separator: "\n")
    }

    @Test("Every recorded reply reads the same as before the registry")
    func sameReplies() throws {
        let replies = try JSONDecoder().decode(
            [Reply].self, from: Data(contentsOf: Self.folder.appendingPathComponent("replies.json")))
        let read = replies.map { Self.read($0.text) }
        let file = Self.folder.appendingPathComponent("replies-read.json")
        if Self.recording {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(read).write(to: file)
        }
        let before = try JSONDecoder().decode([String].self, from: Data(contentsOf: file))
        #expect(before.count == replies.count)
        for (index, (now, then)) in zip(read, before).enumerated() where now != then {
            Issue.record("reply \(index) from \(replies[index].from) reads differently")
        }
    }
}
