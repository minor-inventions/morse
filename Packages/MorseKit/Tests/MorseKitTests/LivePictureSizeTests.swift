import Foundation
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseModels

/// How small can the brain's picture get before answers go wrong, and what does each size
/// save on the first word? `PictureScenes`' fourteen questions (ten that need the picture,
/// two in small print, two the element list answers) through Morse's real request at each
/// size, taking turns, judged right or wrong by the words the answer has to contain. Also
/// the request body's size and how long it took to go out. `just assistant-timing pictures`
/// runs both providers (MORSE_TIMING_N rounds, default 2): about 250 requests of
/// 9,000–17,000 tokens, about 12 cents. `MORSE_PICTURE_CASES=small` asks only the small
/// print. Results: docs/research/assistant-latency.md §2c. MORSE_PICTURE_DUMP=<folder>
/// saves each scene at each size, to look at.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_ASSISTANT"] == "1"), .serialized)
struct LivePictureSizeTests {
    struct Variant {
        var name: String
        /// Longest side sent; nil for the picture as captured (1,568).
        var longestSide: Int?
        /// OpenAI's `detail: low`: the provider shrinks it to 512 and charges 85 tokens.
        var low = false
    }

    let env = ProcessInfo.processInfo.environment
    var rounds: Int { env["MORSE_TIMING_N"].flatMap(Int.init) ?? 2 }

    func key(_ variable: String, account: String) -> String? {
        if let key = env[variable], !key.isEmpty { return key }
        return Keychain().key(for: account)
    }

    static let screens = Dictionary(
        uniqueKeysWithValues: PictureScenes.scenes.keys.map { ($0, PictureScenes.screen($0)) })

    static func question(_ test: PictureScenes.Case, _ variant: Variant) -> Question {
        var screen = screens[test.scene]!
        if let side = variant.longestSide { screen.shrinkForBrain(longestSide: side) }
        return Question(
            text: test.question, screen: screen, capabilities: Capabilities.standard(cloud: true, actions: true),
            page: AssistantPrompt.page)
    }

    @Test func openAI() async throws {
        let key = try #require(key("OPENAI_API_KEY", account: "openai-compatible:api.openai.com"), "no OpenAI key")
        let model = env["MORSE_TIMING_MODEL"] ?? "gpt-6-luna"
        let assistant = OpenAICompatibleAssistant(
            baseURL: OpenAICompatibleCleanup.openAI, model: model, key: key, provider: "OpenAI",
            reasoningEffort: CleanupProvider.openAI.model(model)?.reasoningEffort)
        let variants = [
            Variant(name: "1568 (today)"), Variant(name: "1024", longestSide: 1024),
            Variant(name: "768", longestSide: 768),
            Variant(name: "512", longestSide: 512), Variant(name: "detail low", low: true),
        ]
        try await run(model, variants) { question, variant in
            var body = assistant.body(question)
            body["stream_options"] = ["include_usage": true]
            if variant.low { body["messages"] = Self.lowDetail(body["messages"]) }
            return LiveAssistantTimingTests.request(assistant.endpoint, ["Authorization": "Bearer \(key)"], body)
        }
    }

    @Test func anthropic() async throws {
        let key = try #require(key("ANTHROPIC_API_KEY", account: "anthropic"), "no Anthropic key")
        let model = env["MORSE_TIMING_ANTHROPIC_MODEL"] ?? "claude-haiku-5-5"
        let assistant = AnthropicAssistant(model: model, key: key)
        let variants = [
            Variant(name: "1568 (today)"), Variant(name: "1024", longestSide: 1024),
            Variant(name: "768", longestSide: 768),
            Variant(name: "512", longestSide: 512),
        ]
        try await run(model, variants) { question, _ in
            LiveAssistantTimingTests.request(
                AnthropicCleanup.endpoint, ["x-api-key": key, "anthropic-version": "2026-10-21"],
                assistant.body(question))
        }
    }

    /// Each scene at each size, as JPEGs in MORSE_PICTURE_DUMP, to look at. No network.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MORSE_PICTURE_DUMP"] != nil)) func pictures() throws {
        let folder = URL(fileURLWithPath: env["MORSE_PICTURE_DUMP"]!)
        for name in Self.screens.keys {
            for side in [1568, 1024, 768, 512] {
                let picture = try #require(PictureSize.shrunk(Self.screens[name]!.picture!, longestSide: side))
                try picture.write(to: folder.appendingPathComponent("\(name)-\(side).jpg"))
            }
        }
    }

    /// Chat Completions messages with `detail: low` on every picture.
    static func lowDetail(_ messages: Any?) -> Any? {
        guard var messages = messages as? [[String: Any]] else { return messages }
        for index in messages.indices {
            guard var parts = messages[index]["content"] as? [[String: Any]] else { continue }
            for part in parts.indices where parts[part]["type"] as? String == "image_url" {
                var image = parts[part]["image_url"] as? [String: Any] ?? [:]
                image["detail"] = "low"
                parts[part]["image_url"] = image
            }
            messages[index]["content"] = parts
        }
        return messages
    }

    func run(_ label: String, _ variants: [Variant], request: (Question, Variant) throws -> URLRequest) async throws {
        let session = URLSession(configuration: .ephemeral)
        _ = try await LiveAssistantTimingTests.time(
            session, request(Self.question(PictureScenes.cases[0], variants[0]), variants[0]))
        var results: [String: [(right: Bool, textOnly: Bool, small: Bool, timing: LiveAssistantTimingTests.Timing)]] =
            [:]
        // MORSE_PICTURE_CASES=small: only the small-print questions.
        let cases = PictureScenes.cases.filter { env["MORSE_PICTURE_CASES"] != "small" || $0.small }
        for round in 0..<rounds {
            for (index, test) in cases.enumerated() {
                for offset in 0..<variants.count {
                    let variant = variants[(index + round + offset) % variants.count]
                    try await Task.sleep(for: .seconds(1))
                    let timing = try await LiveAssistantTimingTests.time(
                        session, request(Self.question(test, variant), variant))
                    let answer = timing.answer.lowercased()
                    let right = test.right.contains { answer.contains($0) }
                    results[variant.name, default: []].append((right, test.textOnly, test.small, timing))
                    if !right {
                        print("WRONG \(label) \(variant.name) | \(test.question) | \(timing.answer.prefix(200))")
                    }
                }
            }
        }
        func rank(_ values: [Int], _ fraction: Double) -> Int {
            let sorted = values.sorted()
            return sorted.isEmpty
                ? 0 : sorted[min(sorted.count, Int((fraction * Double(sorted.count)).rounded(.up))) - 1]
        }
        for variant in variants {
            let list = results[variant.name] ?? []
            let picture = list.filter { !$0.textOnly && !$0.small }
            let small = list.filter(\.small)
            let text = list.filter(\.textOnly)
            let first = list.map(\.timing.firstToken)
            print(
                "\(label) \(variant.name): picture questions \(picture.filter(\.right).count)/\(picture.count) right, text questions \(text.filter(\.right).count)/\(text.count), small print \(small.filter(\.right).count)/\(small.count), first token median \(rank(first, 0.5)) ms, p90 \(rank(first, 0.9)) ms, input \(rank(list.map(\.timing.input), 0.5)) tokens, body \(rank(list.map(\.timing.bodyBytes), 0.5) / 1000) KB, upload median \(rank(list.map(\.timing.upload), 0.5)) ms p90 \(rank(list.map(\.timing.upload), 0.9)) ms, then to first byte \(rank(list.map(\.timing.serverWait), 0.5)) ms"
            )
        }
    }
}
