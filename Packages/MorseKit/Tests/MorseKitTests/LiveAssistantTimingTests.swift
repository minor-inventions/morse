import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MorseAgent
@testable import MorseCore
@testable import MorseModels

/// Does the brain's prompt cache, and what does it save on the first word? Morse's real
/// request (the prompt and tools the registry builds, a screen's text and a mock window's
/// picture, made-up questions) sent through the adapters' own bodies, against the real
/// provider with the key saved in Settings or OPENAI_API_KEY / ANTHROPIC_API_KEY.
/// Interleaved: as built, then the same with a unique line at the very start of the system
/// prompt, which nothing can have cached. `just assistant-timing`. About 12,000 (OpenAI)
/// to 16,600 (Anthropic) tokens a request, 21 requests: 2–3 cents per provider at GPT-6
/// Luna or Haiku 5.5 prices (MORSE_TIMING_N pairs, default 10). Results: docs/research/assistant-latency.md.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_ASSISTANT"] == "1"), .serialized)
struct LiveAssistantTimingTests {
    let env = ProcessInfo.processInfo.environment
    var pairs: Int { env["MORSE_TIMING_N"].flatMap(Int.init) ?? 10 }

    static let questions = [
        "what does the export button do here", "how do I change the plan on this page",
        "why is the second row red", "what's the difference between these two options",
        "is there a way to undo that", "where would I find the billing settings",
        "summarize what this window is showing", "which of these is the cheapest",
        "what does the warning at the top mean", "how do I share this with someone",
        "what's this chart about", "can I rename this file from here",
    ]

    func key(_ variable: String, account: String) -> String? {
        if let key = env[variable], !key.isEmpty { return key }
        return Keychain().key(for: account)
    }

    /// The mock window from the drawing prototype, as the JPEG `ScreenPicture` would send.
    static func picture() throws -> Data {
        let png = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../research/assistant/mock/mock.png").standardized
        let source = try #require(CGImageSourceCreateWithURL(png as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// A settings-like window: ~80 elements of made-up text, a few thousand characters.
    static func screen(_ picture: Data, variant: Int) -> Screen {
        var elements: [Screen.Element] = []
        for row in 1...80 {
            let label =
                row % 7 == 0
                ? "Button \(row): Export report"
                : "Row \(row + variant): Plan item \(row) with a short description of what it includes and costs"
            elements.append(Screen.Element(id: row, role: row % 7 == 0 ? "Button" : "StaticText", label: label))
        }
        return Screen(app: "Safari", title: "Billing — Example", elements: elements, picture: picture)
    }

    static func question(_ index: Int, picture: Data) -> Question {
        Question(
            text: questions[index % questions.count], screen: screen(picture, variant: index),
            capabilities: Capabilities.standard(cloud: true, actions: true), page: AssistantPrompt.page)
    }

    @Test func openAI() async throws {
        let key = try #require(key("OPENAI_API_KEY", account: "openai-compatible:api.openai.com"), "no OpenAI key")
        let model = env["MORSE_TIMING_MODEL"] ?? "gpt-6-luna"
        let assistant = OpenAICompatibleAssistant(
            baseURL: OpenAICompatibleCleanup.openAI, model: model, key: key, provider: "OpenAI",
            reasoningEffort: CleanupProvider.openAI.model(model)?.reasoningEffort)
        try await run("OpenAI \(model)") { question, busted in
            var body = assistant.body(question)
            body["stream_options"] = ["include_usage": true]
            if busted, var messages = body["messages"] as? [[String: Any]],
                let system = messages[0]["content"] as? String
            {
                messages[0]["content"] = "Request \(UUID().uuidString).\n\n" + system
                body["messages"] = messages
            }
            return Self.request(assistant.endpoint, ["Authorization": "Bearer \(key)"], body)
        }
    }

    /// What makes GPT-6 Luna's first word slow for Morse: today's request against the same
    /// without the picture, without the canvas brief, and without both. MORSE_TIMING_N runs
    /// of each (default 20), taking turns. `just assistant-timing openAIVariants`. About 81
    /// requests of 5,000–12,000 tokens: about 4 cents.
    @Test func openAIVariants() async throws {
        let key = try #require(key("OPENAI_API_KEY", account: "openai-compatible:api.openai.com"), "no OpenAI key")
        let model = env["MORSE_TIMING_MODEL"] ?? "gpt-6-luna"
        let assistant = OpenAICompatibleAssistant(
            baseURL: OpenAICompatibleCleanup.openAI, model: model, key: key, provider: "OpenAI",
            reasoningEffort: CleanupProvider.openAI.model(model)?.reasoningEffort)
        let runs = env["MORSE_TIMING_N"].flatMap(Int.init) ?? 20
        let picture = try Self.picture()
        let noCanvas = Capabilities(
            ShowCapabilities.all.filter { $0.id != "canvas" } + DoCapabilities.all, cloud: true, actions: true)
        let variants: [(String, Bool, Bool)] = [
            ("(a) today", true, true), ("(b) no picture", false, true), ("(c) no canvas brief", true, false),
            ("(d) neither", false, false),
        ]
        func question(_ index: Int, picture keep: Bool, canvas: Bool) -> Question {
            var question = Self.question(index, picture: picture)
            if !keep { question.screen?.picture = nil }
            if !canvas { question.capabilities = noCanvas }
            return question
        }
        func request(_ question: Question) -> URLRequest {
            var body = assistant.body(question)
            body["stream_options"] = ["include_usage": true]
            return Self.request(assistant.endpoint, ["Authorization": "Bearer \(key)"], body)
        }
        let session = URLSession(configuration: .ephemeral)
        // Warm the connection and each variant's cache, as a second question would find them.
        for (_, keep, canvas) in variants {
            _ = try await Self.time(session, request(question(99, picture: keep, canvas: canvas)))
        }
        var times: [String: [Timing]] = [:]
        for run in 0..<runs {
            for offset in 0..<variants.count {
                let (name, keep, canvas) = variants[(run + offset) % variants.count]
                try await Task.sleep(for: .seconds(1.5))
                let timing = try await Self.time(session, request(question(run, picture: keep, canvas: canvas)))
                print("\(name)  \(timing)")
                times[name, default: []].append(timing)
            }
        }
        func rank(_ values: [Int], _ fraction: Double) -> Int {
            let sorted = values.sorted()
            return sorted[min(sorted.count, Int((fraction * Double(sorted.count)).rounded(.up))) - 1]
        }
        for (name, _, _) in variants {
            let list = times[name] ?? []
            let first = list.map(\.firstToken)
            print(
                "\(model) \(name): first token median \(rank(first, 0.5)) ms, p90 \(rank(first, 0.9)) ms, input \(rank(list.map(\.input), 0.5)) tokens (cached \(rank(list.map(\.cached), 0.5))), \(list.count) runs"
            )
        }
    }

    @Test func anthropic() async throws {
        let key = try #require(key("ANTHROPIC_API_KEY", account: "anthropic"), "no Anthropic key")
        let model = env["MORSE_TIMING_ANTHROPIC_MODEL"] ?? "claude-haiku-5-5"
        let assistant = AnthropicAssistant(model: model, key: key)
        try await run("Anthropic \(model)") { question, busted in
            var body = assistant.body(question)
            if busted, var system = body["system"] as? [[String: Any]], let text = system[0]["text"] as? String {
                system[0]["text"] = "Request \(UUID().uuidString).\n\n" + text
                body["system"] = system
            }
            return Self.request(
                AnthropicCleanup.endpoint, ["x-api-key": key, "anthropic-version": "2026-10-21"], body)
        }
    }

    /// One warm-up, then `pairs` of as built / nothing cached, taking turns going first.
    func run(_ label: String, request: (Question, Bool) throws -> URLRequest) async throws {
        let picture = try Self.picture()
        let session = URLSession(configuration: .ephemeral)
        _ = try await Self.time(session, request(Self.question(99, picture: picture), false))
        var cached: [Timing] = []
        var busted: [Timing] = []
        for pair in 0..<pairs {
            for bust in pair % 2 == 0 ? [false, true] : [true, false] {
                try await Task.sleep(for: .seconds(2))
                let timing = try await Self.time(session, request(Self.question(pair, picture: picture), bust))
                print("\(label) \(bust ? "nothing cached" : "as built")  \(timing)")
                if bust { busted.append(timing) } else { cached.append(timing) }
            }
        }
        func median(_ values: [Int]) -> Int { values.sorted()[values.count / 2] }
        print(
            "\(label): first token median \(median(cached.map(\.firstToken))) ms as built (cached \(median(cached.map(\.cached))) of \(median(cached.map(\.input))) tokens), "
                + "\(median(busted.map(\.firstToken))) ms with nothing cached (cached \(median(busted.map(\.cached))))")
    }

    struct Timing: CustomStringConvertible {
        var firstToken: Int
        var input: Int
        var cached: Int
        var written: Int
        /// The answer's text, for judging; never printed whole.
        var answer = ""
        /// The request body's size, and URLSession's own clock: from the first byte of the
        /// request to its last (the upload), then to the first byte of the reply.
        var bodyBytes = 0
        var upload = -1
        var serverWait = -1
        var description: String {
            "first token \(firstToken) ms, input \(input) tokens, cached \(cached), written \(written)"
        }
    }

    static func request(_ url: URL, _ headers: [String: String], _ body: [String: Any]) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Streams one answer: time to its first text or tool call, and the token counts the
    /// provider reports (OpenAI's `cached_tokens`; Anthropic's cache read and write).
    static func time(_ session: URLSession, _ request: URLRequest) async throws -> Timing {
        let start = ContinuousClock.now
        let metrics = Metrics()
        let (bytes, response) = try await session.bytes(for: request, delegate: metrics)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        var first: Duration?
        var timing = Timing(firstToken: -1, input: 0, cached: 0, written: 0)
        var error = ""
        for try await line in bytes.lines {
            guard status == 200 else {
                error += line
                continue
            }
            guard line.hasPrefix("data: "), line != "data: [DONE]",
                let json = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [String: Any]
            else { continue }
            // OpenAI
            let delta = (json["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any]
            let text = (delta?["content"] as? String) ?? ""
            timing.answer += text
            if first == nil, !text.isEmpty || delta?["tool_calls"] != nil { first = start.duration(to: .now) }
            if let usage = json["usage"] as? [String: Any], let prompt = usage["prompt_tokens"] as? Int {
                timing.input = prompt
                timing.cached = (usage["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] as? Int ?? 0
            }
            // Anthropic
            if json["type"] as? String == "content_block_delta",
                let delta = json["delta"] as? [String: Any], delta["type"] as? String == "text_delta"
            {
                timing.answer += delta["text"] as? String ?? ""
            }
            if json["type"] as? String == "message_start",
                let usage = (json["message"] as? [String: Any])?["usage"] as? [String: Any]
            {
                let read = usage["cache_read_input_tokens"] as? Int ?? 0
                let written = usage["cache_creation_input_tokens"] as? Int ?? 0
                timing.cached = read
                timing.written = written
                timing.input = (usage["input_tokens"] as? Int ?? 0) + read + written
            }
            if json["type"] as? String == "content_block_start" || json["type"] as? String == "content_block_delta",
                first == nil
            {
                let block = (json["delta"] ?? json["content_block"]) as? [String: Any]
                let kind = block?["type"] as? String
                if kind == "text_delta" || kind == "tool_use" { first = start.duration(to: .now) }
            }
        }
        if status != 200 { Issue.record("HTTP \(status): \(error.prefix(300))") }
        timing.firstToken =
            first.map { Int($0.components.seconds * 1000 + $0.components.attoseconds / 1_000_000_000_000_000) } ?? -1
        for _ in 0..<50 where metrics.value == nil { try await Task.sleep(for: .milliseconds(10)) }
        if let transaction = metrics.value?.transactionMetrics.last {
            timing.bodyBytes = Int(transaction.countOfRequestBodyBytesSent)
            if let start = transaction.requestStartDate, let end = transaction.requestEndDate {
                timing.upload = Int(end.timeIntervalSince(start) * 1000)
                if let reply = transaction.responseStartDate {
                    timing.serverWait = Int(reply.timeIntervalSince(end) * 1000)
                }
            }
        }
        return timing
    }
}

/// Keeps a task's metrics: when its request started and finished going out.
final class Metrics: NSObject, URLSessionTaskDelegate, @unchecked Sendable {  // @unchecked: `value` is behind `lock`
    private let lock = NSLock()
    private var collected: URLSessionTaskMetrics?
    var value: URLSessionTaskMetrics? { lock.withLock { collected } }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        lock.withLock { collected = metrics }
    }
}
