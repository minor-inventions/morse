import Foundation
import MorseCore
import Testing

@testable import MorseAgent
@testable import MorseModels
@testable import MorseSpeech
@testable import MorseVoice

/// Kokoro on this Mac: downloads it from the pinned commit once (about 95 MB), checks it,
/// and times the first sentence of an answer. Nothing plays and no microphone opens.
/// `MORSE_LIVE_VOICE=1 just test --filter LiveVoice`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_VOICE"] == "1"))
struct LiveVoiceTests {
    static let sentences = [
        "Large language models predict the next word in a piece of text.",
        "They learn which words tend to follow which by reading a huge amount of writing.",
        "When you ask a question, the model writes an answer one word at a time.",
    ]

    @Test func kokoroFirstSentence() async throws {
        let verifying = ProcessInfo.processInfo.environment["MORSE_VOICE_UNPINNED"] != "1"
        let loading = ContinuousClock.now
        let voice = try await KokoroVoice.load(verifying: verifying)
        print("kokoro: loaded in \(loading.duration(to: .now).milliseconds) ms")
        // The first call after loading warms the chain up; the app does this at launch.
        _ = try await voice.speak("Ready.")
        var times: [Int] = []
        for round in 0..<5 {
            for (index, sentence) in Self.sentences.enumerated() {
                let started = ContinuousClock.now
                let audio = try await voice.speak(sentence)
                let took = started.duration(to: .now).milliseconds
                if index == 0 { times.append(took) }
                if round == 0 {
                    print("kokoro: \(String(format: "%.1f", audio.seconds)) s of speech in \(took) ms")
                }
                #expect(audio.seconds > 1)
            }
        }
        let sorted = times.sorted()
        print("kokoro first sentence: median \(sorted[sorted.count / 2]) ms, worst \(sorted.last!) ms, \(times)")
    }
}

/// Fish Audio over the internet (ADR 0033): a first piece's text in → its first audio out,
/// with the key saved in Settings (or FISH_AUDIO_KEY). A sentence of about 40 bytes a run,
/// 11 runs: well under a cent. `MORSE_LIVE_VOICE=1 just test --filter FishFirstAudio`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_VOICE"] == "1"))
struct FishFirstAudioTests {
    static let pieces = [
        "That button exports the report,", "Large language models predict the next word,",
        "The build fails because one test times out.", "Sure, here's the short version:",
    ]

    @Test func firstAudio() async throws {
        let env = ProcessInfo.processInfo.environment
        let key = try #require(env["FISH_AUDIO_KEY"] ?? Keychain().key(for: "fish-audio"), "no Fish Audio key")
        let voice = FishAudioVoice(key: key, voiceID: FishAudioVoice.defaultVoice)
        // The first request opens the connection, as the warm-up would.
        for try await _ in voice.stream("Ready.") { break }
        var times: [Int] = []
        for run in 0..<10 {
            try await Task.sleep(for: .seconds(1))  // timing-ok: live run, opt-in
            let started = ContinuousClock.now
            for try await _ in voice.stream(Self.pieces[run % Self.pieces.count]) { break }
            times.append(started.duration(to: .now).milliseconds)
        }
        let sorted = times.sorted()
        print("fish first audio: median \(sorted[sorted.count / 2]) ms, p90 \(sorted[8]) ms, \(times)")
    }
}

/// End of question → first audio, through every stage but the model: a local server
/// streams a fake answer the way a model does, the OpenAI-compatible adapter reads it, the
/// sentence cutter finds the first sentence, a voice renders it, and the speaker (muted)
/// queues it on the Mac's output. `MORSE_LIVE_VOICE=1 just test --filter AnswerLatency`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_VOICE"] == "1"), .serialized)
struct AnswerLatencyTests {
    /// About 12 words, then more, as a fast model writes them: one token every `gap`.
    static func server(first: Duration, gap: Duration) throws -> FakeServer {
        let words = (LiveVoiceTests.sentences.joined(separator: " ")).split(separator: " ").map { "\($0) " }
        let events =
            words.map { word in
                let text = String(
                    decoding: try! JSONSerialization.data(withJSONObject: word, options: .fragmentsAllowed),
                    as: UTF8.self)
                return #"{"choices":[{"delta":{"content":\#(text)},"finish_reason":null}]}"#
            } + [#"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#]
        return try FakeServer(events: events, every: gap, first: first)
    }

    func measure(_ voice: any TextToSpeech, first: Duration, gap: Duration, runs: Int = 10) async throws -> [Int] {
        let server = try Self.server(first: first, gap: gap)
        let base = try await server.start()
        defer { server.stop() }
        let assistant = OpenAICompatibleAssistant(baseURL: base, model: "fake", key: nil, provider: "fake")
        var times: [Int] = []
        for _ in 0..<runs {
            let speaker = Speaker(muted: true)
            let turn = AssistantTurn(assistant: assistant, voice: voice, output: speaker, provider: "fake")
            // Only the first sentence matters here: the speaker stops once it's queued.
            let answer = await turn.run(Question(text: "How do LLMs work?")) { event in
                if event == .speaking { Task { await speaker.stop() } }
            }
            times.append(try #require(answer.firstAudio).milliseconds)
        }
        return times.sorted()
    }

    func report(_ name: String, _ times: [Int]) {
        print("\(name): median \(times[times.count / 2]) ms, p90 \(times[times.count * 9 / 10]) ms, all \(times)")
    }

    @Test func endOfQuestionToFirstAudio() async throws {
        let kokoro = try await KokoroVoice.load()
        _ = try await kokoro.speak("Morse is ready to answer your questions.")
        let apple = AppleVoice()
        _ = try await apple.speak("Ready.")
        // A model that starts at once and writes 50 tokens a second: Morse's own share.
        report("kokoro, instant model, 20 ms/token", try await measure(kokoro, first: .zero, gap: .milliseconds(20)))
        report("apple, instant model, 20 ms/token", try await measure(apple, first: .zero, gap: .milliseconds(20)))
        // Fish Audio's path against a local server that answers at once: Morse's share of
        // the cloud voice (request, PCM decode, fallback wrapper), not Fish's own time.
        let fish = try FishAudioVoiceTests.audioServer(pieces: 20, gap: .milliseconds(20))
        defer { fish.stop() }
        let fishVoice = FallbackVoice(try await FishAudioVoiceTests.voice(fish), else: kokoro)
        report(
            "fish via local server, instant model, 20 ms/token",
            try await measure(fishVoice, first: .zero, gap: .milliseconds(20)))
        // The same with a model that takes 500 ms to its first word.
        report(
            "kokoro, 500 ms first token", try await measure(kokoro, first: .milliseconds(500), gap: .milliseconds(20)))
    }
}
