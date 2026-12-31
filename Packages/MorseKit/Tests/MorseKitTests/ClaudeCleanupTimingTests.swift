import Foundation
import Testing

@testable import MorseContext
@testable import MorseDictation
@testable import MorseModels

/// Explicit opt-in only. Uses the local Claude Code login and synthetic speech, never the clipboard.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_CLAUDE_TIMING"] == "1"))
struct ClaudeCleanupTimingTests {
    private struct ClaudeCleanup: Cleanup {
        let client: ClaudeCLI
        let name: String

        func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
            try await client.reply(
                to: CleanupPrompt.message(text), instructions: CleanupPrompt.system, model: name)
        }
    }

    @Test func synthetic() async throws {
        let client = try #require(
            ClaudeCLI.installed(
                home: FileManager.default.homeDirectoryForCurrentUser, systemRoot: URL(fileURLWithPath: "/"),
                environment: ProcessInfo.processInfo.environment))
        let start = ContinuousClock.now
        let models = try await client.models()
        guard client.signInMethod == "Claude.ai" else {
            Issue.record("Expected a direct Claude.ai sign-in. No task sent.")
            return
        }
        let model = try #require(models.first { $0.id.contains("haiku") } ?? models.first { $0.id.contains("sonnet") })
        print("Claude discovery \(start.duration(to: .now)), model \(model.id)")
        let engine = ClaudeCleanup(client: client, name: model.id)
        let samples = [
            ("short", "um send it to the the design team"),
            ("medium", LiveCleanupTimingTests.medium),
            ("long", LiveCleanupTimingTests.long),
            (
                "correction",
                "please schedule the review for Tuesday no Wednesday at 4 pm and don't invite the contractors"
            ),
        ]
        for index in 0..<12 {
            let (label, text) = samples[index % samples.count]
            let pipeline = Pipeline(speech: FixedSpeech(text: text), cleanup: engine)
            let context = Context(place: .prose)
            let baseline = try await pipeline.run(testTone, context: context, mode: .dictate)
            let clock = ContinuousClock.now
            let result = try await pipeline.run(testTone, context: context, mode: .clean)
            let elapsed = clock.duration(to: .now)
            let outcome: String
            switch result.cleanup {
            case .cleaned: outcome = result.outcome == baseline.outcome ? "unchanged" : "polished"
            case .notNeeded: outcome = "skipped"
            case .failed(.timeout): outcome = "timeout"
            case .failed(.changedMeaning): outcome = "meaning guard"
            case .failed(.unusable): outcome = "unusable"
            default:
                Issue.record("Claude unavailable. Stopping without retry.")
                return
            }
            print("Claude timing \(index + 1) \(label) \(elapsed) \(outcome)")
        }
    }
}
