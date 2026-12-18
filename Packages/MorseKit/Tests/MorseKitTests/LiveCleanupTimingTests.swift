import Foundation
import Testing

@testable import MorseCore
@testable import MorseDictation
@testable import MorseModels

/// Where a cleanup request's time goes, against OpenAI with the key saved in
/// Settings (or OPENAI_API_KEY). Made-up prompts only; each run costs a
/// fraction of a cent. `just cleanup-timing <test>`, where <test> is one of:
/// - `models`: DNS, TCP+TLS, wait, first token and the rest, per model.
///   MORSE_TIMING_MODELS="gpt-6-luna@none,gpt-5.4-nano@none@priority" (model@effort@tier).
/// - `spread`: first-token times over many requests in a row (MORSE_TIMING_N, default 40).
/// - `idle`: whether a connection survives 5–130 s of quiet.
/// - `beforeAfter`: one reply at the end (the old way) against streaming
///   with a backup, interleaved (MORSE_TIMING_N each, MORSE_TIMING_BACKUP_MS, default 1000).
/// Results so far: docs/research/cleanup-latency.md.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_TIMING"] == "1"), .serialized)
struct LiveCleanupTimingTests {
    static let short = "open the read me and fix the typo"
    static let medium =
        "so um I think we should we should refactor the use effect hook in the settings view before we ship"
    static let long = """
        okay so here's the plan for today um first I want to look at the settings view because the cleanup \
        toggle doesn't remember its state after a restart and I think that's because we read the defaults \
        before the app finishes launching uh then I want to fix the the popover so it shows the model name \
        and not the provider and after that we should probably write a test for the migration code because \
        nobody has tested it and if it breaks people lose their keys which would be bad and then if there's \
        time left I want to try the new speech model on my own recordings and see if it handles the names \
        in this project better than the old one did you know like parakeet and fluid audio
        """
    static let texts = [("short", short), ("medium", medium), ("long", long)]

    let env = ProcessInfo.processInfo.environment
    var n: Int { env["MORSE_TIMING_N"].flatMap(Int.init) ?? 40 }

    func key() throws -> String {
        try #require(env["OPENAI_API_KEY"] ?? Keychain().key(for: "openai-compatible:api.openai.com"), "no OpenAI key")
    }

    @Test func models() async throws {
        let key = try key()
        for spec in (env["MORSE_TIMING_MODELS"] ?? "gpt-6-luna@none").split(separator: ",") {
            let parts = spec.split(separator: "@", omittingEmptySubsequences: false).map(String.init)
            var extra: [String: Any] = [:]
            if parts.count > 1, !parts[1].isEmpty { extra["reasoning_effort"] = parts[1] }
            if parts.count > 2, !parts[2].isEmpty { extra["service_tier"] = parts[2] }
            let probe = Probe()
            // The first request opens the connection; the rest reuse it.
            try await probe.time(Self.request(key, parts[0], Self.short, extra), "\(spec) first")
            for round in 1...2 {
                for (name, text) in Self.texts {
                    try await probe.time(Self.request(key, parts[0], text, extra), "\(spec) \(name) #\(round)")
                }
            }
        }
    }

    @Test func spread() async throws {
        let key = try key()
        let probe = Probe()
        for i in 1...n {
            let (name, text) = Self.texts[i % 2]
            try await probe.time(Self.request(key, "gpt-6-luna", text, ["reasoning_effort": "none"]), "spread \(name)")
            try await Task.sleep(for: .seconds(2))  // timing-ok: live timing run, opt-in
        }
    }

    @Test func idle() async throws {
        let key = try key()
        let probe = Probe()
        for gap in [0, 5, 20, 45, 90, 130] {
            try await Task.sleep(for: .seconds(gap))  // timing-ok: live timing run, opt-in
            try await probe.time(
                Self.request(key, "gpt-6-luna", Self.medium, ["reasoning_effort": "none"]), "after \(gap)s quiet")
        }
    }

    @Test func beforeAfter() async throws {
        let key = try key()
        let model = "gpt-6-luna"
        let cleanup = OpenAICompatibleCleanup(
            provider: .openAI, baseURL: OpenAICompatibleCleanup.openAI, model: model, key: key)
        let backupAfter = Duration.milliseconds(env["MORSE_TIMING_BACKUP_MS"].flatMap(Int.init) ?? 1000)
        for i in 0..<(2 * n) {
            let (name, text) = Self.texts[(i / 2) % 3]
            let before = i % 4 == 0 || i % 4 == 3  // take turns going first
            let started = ContinuousClock.now
            var note = ""
            if before {
                // The request as it was: no `stream`, the whole reply at once.
                let body: [String: Any] = [
                    "model": model, "reasoning_effort": "none",
                    "messages": [
                        ["role": "system", "content": CleanupPrompt.system],
                        ["role": "user", "content": CleanupPrompt.message(text)],
                    ],
                ]
                _ = try await URLSession.shared.postJSON(
                    cleanup.endpoint, headers: ["Authorization": "Bearer \(key)"], body: body)
            } else {
                let (reply, run) = try await cleanup.clean(text, backupAfter: backupAfter)
                #expect(!reply.isEmpty)
                note = "first text \(run.firstText?.milliseconds ?? -1), backup \(run.backup)"
            }
            print("\(before ? "before" : "after") \(name) \(started.duration(to: .now).milliseconds) ms \(note)")
            try await Task.sleep(for: .milliseconds(1500))  // timing-ok: live timing run, opt-in
        }
    }

    static func request(_ key: String, _ model: String, _ text: String, _ extra: [String: Any]) -> URLRequest {
        var body: [String: Any] = [
            "model": model, "stream": true, "stream_options": ["include_usage": true],
            "messages": [
                ["role": "system", "content": CleanupPrompt.system],
                ["role": "user", "content": CleanupPrompt.message(text)],
            ],
        ]
        body.merge(extra) { _, new in new }
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }
}

/// One session that keeps its connection, timing each streamed request.
private final class Probe: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    // @unchecked: `metrics` is written on the session's delegate queue when a
    // task ends and read only after `time` has waited for that.
    private var metrics: URLSessionTaskTransactionMetrics?
    private lazy var session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        self.metrics = metrics.transactionMetrics.last
    }

    func time(_ request: URLRequest, _ label: String) async throws {
        let start = Date()
        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        var first: Date?
        var usage = ""
        var body = ""
        for try await line in bytes.lines {
            guard status == 200 else {
                body += line
                continue
            }
            guard line.hasPrefix("data: "), line != "data: [DONE]" else { continue }
            let json = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [String: Any]
            let delta = (json?["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any]
            if first == nil, let text = delta?["content"] as? String, !text.isEmpty { first = Date() }
            if let counts = json?["usage"] as? [String: Any] {
                let reasoning = (counts["completion_tokens_details"] as? [String: Any])?["reasoning_tokens"] ?? 0
                let cached = (counts["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] ?? 0
                usage =
                    "tokens in \(counts["prompt_tokens"] ?? 0) (cached \(cached)), out \(counts["completion_tokens"] ?? 0) (reasoning \(reasoning))"
            }
        }
        let end = Date()
        guard status == 200 else {
            print("\(label): HTTP \(status) \(body.prefix(200))")
            return
        }
        // timing-ok: live timing run, opt-in (metrics arrive just after the body)
        try await Task.sleep(for: .milliseconds(50))
        let m = metrics
        func ms(_ a: Date?, _ b: Date?) -> String {
            guard let a, let b else { return "-" }
            return "\(Int((b.timeIntervalSince(a) * 1000).rounded()))"
        }
        print(
            "\(label): total \(ms(start, end)) | \(m?.networkProtocolName ?? "?"), reused \(m?.isReusedConnection ?? false), "
                + "dns \(ms(m?.domainLookupStartDate, m?.domainLookupEndDate)), "
                + "tcp+tls \(ms(m?.connectStartDate, m?.connectEndDate)) | wait \(ms(m?.requestEndDate, m?.responseStartDate)), "
                + "first token \(ms(start, first)), rest \(ms(first, end)) | \(usage)")
    }
}
