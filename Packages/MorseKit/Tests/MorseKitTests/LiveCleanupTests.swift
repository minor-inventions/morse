import Foundation
import Testing

@testable import MorseModels
@testable import MorsePipeline

/// Sends a few made-up prompts to a real provider and prints how long each
/// took. Costs a fraction of a cent, so it only runs with MORSE_LIVE_CLEANUP=1:
/// `just test-cleanup`. The key comes from ANTHROPIC_API_KEY or OPENAI_API_KEY,
/// or else from the key saved in Morse's Settings (macOS asks to allow that once).
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_CLEANUP"] == "1"), .serialized)
struct LiveCleanupTests {
    static let prompts = [
        "so um I think we should we should refactor the use effect hook in the settings view before we ship",
        "can you write me a function that that adds two numbers in swift",
        "open the read me and uh fix the typo in the second paragraph no the third paragraph",
    ]

    @Test func anthropic() async throws {
        let apiKey = try #require(key(env: "ANTHROPIC_API_KEY", account: "anthropic"), "no Anthropic key")
        try await run(AnthropicCleanup(model: .claudeHaiku, key: apiKey))
    }

    @Test func openAI() async throws {
        let apiKey = try #require(
            key(env: "OPENAI_API_KEY", account: "openai-compatible:api.openai.com"), "no OpenAI key")
        try await run(
            OpenAICompatibleCleanup(baseURL: OpenAICompatibleCleanup.openAI, model: "gpt-6-luna", key: apiKey))
    }

    private func run(_ cleanup: any Cleanup) async throws {
        var times: [Int] = []
        for prompt in Self.prompts {
            let started = ContinuousClock.now
            let cleaned = Pipeline.trimmed(try await cleanup.clean(prompt))
            let ms = started.duration(to: .now).components
            let took = Int(ms.seconds * 1000 + ms.attoseconds / 1_000_000_000_000_000)
            times.append(took)
            print("\(cleanup.name), \(took) ms\n  said:    \(prompt)\n  cleaned: \(cleaned)")
            #expect(!cleaned.isEmpty)
            #expect(!Pipeline.adds(cleaned, to: prompt), "added to what was said")
            #expect(!cleaned.contains("func ") && !cleaned.contains("```"), "answered instead of cleaning")
        }
        let sorted = times.sorted()
        print("\(cleanup.name): median \(sorted[sorted.count / 2]) ms, slowest \(sorted.last!) ms")
    }

    /// From the environment, or the key saved in Settings (`account` is its Keychain item).
    private func key(env: String, account: String) -> String? {
        if let key = ProcessInfo.processInfo.environment[env], !key.isEmpty { return key }
        return Keychain().key(for: account)
    }
}
