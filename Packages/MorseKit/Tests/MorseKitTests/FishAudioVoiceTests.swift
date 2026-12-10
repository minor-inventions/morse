import Foundation
import Synchronization
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseModels
@testable import MorseVoice

/// Fish Audio's voice against a server on this Mac that answers like Fish's `/v1/tts`:
/// raw 16-bit PCM in HTTP chunks (docs/adr/0033-cloud-voices-the-user-opts-into-with-their-own-k.md).
/// No request reaches Fish Audio.
@Suite(.serialized, .timeLimit(.minutes(1))) struct FishAudioVoiceTests {
    static let key = "sk-fish-test-0123456789"

    /// `count` samples of 16-bit little-endian PCM, each `value`.
    static func pcm(_ count: Int, value: Int16 = 16384) -> Data {
        var data = Data(capacity: count * 2)
        for _ in 0..<count {
            let bits = UInt16(bitPattern: value)
            data.append(UInt8(bits & 0xff))
            data.append(UInt8(bits >> 8))
        }
        return data
    }

    /// A server streaming `pieces` chunks of 2,400 samples (100 ms of speech), `gap` apart.
    static func audioServer(pieces: Int, gap: Duration = .zero, cutOff: Bool = false) throws -> FakeServer {
        let chunks = (0..<pieces).map { index in
            FakeServer.Piece(after: index == 0 ? .zero : gap, data: pcm(2400))
        }
        return try FakeServer(
            pieces: chunks, body: FakeServer.Body(type: "audio/pcm", chunked: true, cutOff: cutOff))
    }

    static func errorServer(_ status: Int) throws -> FakeServer {
        // The server's message quotes the key back, as some do: it must never reach an error or a log.
        try FakeServer(status: status, pieces: [.init(after: .zero, text: #"{"message":"bad key \#(key)"}"#)])
    }

    /// The voice, pointed at `server`.
    static func voice(_ server: FakeServer, voiceID: String = "") async throws -> FishAudioVoice {
        let base = try await server.start().deletingLastPathComponent()
        return FishAudioVoice(key: key, voiceID: voiceID, base: base)
    }

    @Test("Audio arrives in pieces, as PCM at 24 kHz, from the voice picked, with Fish's fastest setting")
    func streams() async throws {
        let server = try Self.audioServer(pieces: 3, gap: .milliseconds(50))
        defer { server.stop() }
        let voice = try await Self.voice(server, voiceID: "my-voice")
        var pieces: [SpokenAudio] = []
        for try await piece in voice.stream("Hello there.") { pieces.append(piece) }
        #expect(pieces.count >= 2)
        #expect(pieces.reduce(0) { $0 + $1.samples.count } == 7200)
        #expect(pieces.allSatisfy { $0.sampleRate == 24_000 && $0.samples.allSatisfy { $0 == 0.5 } })

        let request = try #require(server.requests.last)
        #expect(request.head.hasPrefix("POST /v1/tts "))
        #expect(request.head.lowercased().contains("model: s3-pro"))
        #expect(request.head.contains("Authorization: Bearer \(Self.key)"))
        let json = server.lastJSON
        #expect(json["text"] as? String == "Hello there.")
        #expect(json["reference_id"] as? String == "my-voice")
        #expect(json["format"] as? String == "pcm")
        #expect(json["sample_rate"] as? Int == 24_000)
        #expect(json["latency"] as? String == "low")
    }

    @Test("A blank voice ID uses the default voice")
    func defaultVoice() async throws {
        let server = try Self.audioServer(pieces: 1)
        defer { server.stop() }
        _ = try await Self.voice(server, voiceID: "  ").speak("Hi.")
        #expect(server.lastJSON["reference_id"] as? String == FishAudioVoice.defaultVoice)
    }

    @Test("A sample split across two pieces is put back together")
    func splitSample() {
        var pcm = PCM16()
        let data = Self.pcm(2, value: -32768)
        #expect(pcm.add(data.prefix(3)) == [-1])
        #expect(pcm.add(data.suffix(1)) == [-1])
    }

    @Test(
        "Errors say what went wrong, never with the key",
        arguments: [
            (401, VoiceError.badKey), (403, .badKey), (402, .noCredit), (429, .busy), (503, .busy), (500, .server(500)),
        ])
    func errors(status: Int, expected: VoiceError) async throws {
        let server = try Self.errorServer(status)
        defer { server.stop() }
        let voice = try await Self.voice(server)
        do {
            _ = try await voice.speak("Hello.")
            Issue.record("spoke despite \(status)")
        } catch {
            #expect(error as? VoiceError == expected)
            #expect(!"\(error)".contains(Self.key))
            #expect(!error.localizedDescription.contains(Self.key))
            #expect(!String(reflecting: error).contains(Self.key))
        }
    }

    @Test("A stream that stops mid-sentence is an error, after the audio that did arrive")
    func cutOff() async throws {
        let server = try Self.audioServer(pieces: 2, cutOff: true)
        defer { server.stop() }
        let voice = try await Self.voice(server)
        var samples = 0
        await #expect(throws: VoiceError.self) {
            for try await piece in voice.stream("Hello there.") { samples += piece.samples.count }
        }
        #expect(samples > 0)
    }

    @Test("No server at all: offline")
    func offline() async throws {
        let voice = FishAudioVoice(key: Self.key, voiceID: "", base: URL(string: "http://127.0.0.1:9")!)
        await #expect(throws: VoiceError.offline) { _ = try await voice.speak("Hello.") }
    }

    @Test("When Fish Audio fails, this Mac's voice says why, then says the sentence, and the rest of the answer")
    func fallsBack() async throws {
        let server = try Self.errorServer(401)
        defer { server.stop() }
        let mac = SayingVoice()
        let voice = FallbackVoice(try await Self.voice(server), else: mac)
        #expect(voice.name == "Fish Audio")
        _ = try await voice.speak("First.")
        _ = try await voice.speak("Second.")
        #expect(
            mac.said.withLock { $0 } == [
                "Fish Audio didn't accept your key, so here's this Mac's voice.", "First.", "Second.",
            ])
        // Fish isn't asked again in the same answer.
        #expect(server.requests.count == 1)
        #expect(voice.failure == .badKey)
        #expect(voice.name.hasPrefix("Mac"))
        #expect(!voice.name.contains(Self.key))
    }

    @Test("While Fish Audio works, this Mac's voice says nothing")
    func noFallbackWhenFine() async throws {
        let server = try Self.audioServer(pieces: 1)
        defer { server.stop() }
        let mac = SayingVoice()
        let voice = FallbackVoice(try await Self.voice(server), else: mac)
        let audio = try await voice.speak("Hi.")
        #expect(audio.samples.count == 2400)
        #expect(mac.said.withLock { $0 }.isEmpty && voice.failure == nil)
    }

    @Test("A whole answer through Fish Audio: each sentence starts playing with its first piece")
    func throughATurn() async throws {
        let server = try Self.audioServer(pieces: 3, gap: .milliseconds(20))
        defer { server.stop() }
        let output = PlayedPieces()
        let turn = AssistantTurn(
            assistant: Writes(["One. Two."]), voice: try await Self.voice(server), output: output, provider: "Fake")
        let answer = await turn.run(Question(text: "Go"))
        #expect(answer.sentences == 2)
        #expect(output.played.withLock { $0 }.reduce(0, +) == 14_400)
        #expect(output.played.withLock { $0 }.count >= 4)
    }

    @Test("Stopping mid-sentence silences it at once and fetches nothing more")
    func stopsAtOnce() async throws {
        // Two seconds of speech, a piece every 100 ms: far longer than the test waits.
        let server = try Self.audioServer(pieces: 20, gap: .milliseconds(100))
        defer { server.stop() }
        let output = PlayedPieces()
        let turn = AssistantTurn(
            assistant: Writes(["A long sentence about language models. Another one."]),
            voice: try await Self.voice(server), output: output, provider: "Fake")
        let running = Task { await turn.run(Question(text: "Go")) }
        for _ in 0..<500 where output.played.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!output.played.withLock { $0.isEmpty })
        let stopping = ContinuousClock.now
        running.cancel()
        let answer = await running.value
        let took = stopping.duration(to: .now)
        #expect(answer.stopped)
        #expect(output.stops.withLock { $0 } >= 1)
        // The rest of the speech is ~2 s, so 1 s still tells "stopped" from "played on", with
        // room for a Mac busy with other builds. Nothing played after the stop (below) is the
        // direct proof.
        #expect(took < .seconds(1), "took \(took)")
        let after = output.played.withLock { $0.count }
        try await Task.sleep(for: .milliseconds(300))
        #expect(output.played.withLock { $0.count } == after)
        // The second sentence was never asked for.
        #expect(server.requests.count == 1)
    }

    /// Time from asking for a sentence to its first piece of audio, against the local server
    /// answering at once: Morse's own share of Fish's path (request, decode), not Fish's.
    @Test func firstAudioOverhead() async throws {
        let server = try Self.audioServer(pieces: 5, gap: .milliseconds(20))
        defer { server.stop() }
        let voice = try await Self.voice(server)
        var times: [Int] = []
        for _ in 0..<20 {
            let started = ContinuousClock.now
            for try await _ in voice.stream("Large language models predict the next word.") {
                times.append(Int(started.duration(to: .now).components.attoseconds / 1_000_000_000_000_000))
                break
            }
        }
        times.sort()
        print("fish (local fake server): first audio median \(times[times.count / 2]) ms, worst \(times.last!) ms")
        #expect(times[times.count / 2] < 100)
    }

    @Test("Fish Audio's code never logs the key, the text or the audio")
    func nothingSecretLogged() throws {
        let files = NoTextInLogsTests.swiftFiles().filter {
            ["FishAudioVoice.swift", "FallbackVoice.swift", "AssistantSettings.swift", "VoiceSettingsSection.swift"]
                .contains($0.lastPathComponent)
        }
        #expect(files.count == 4)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for expression in NoTextInLogsTests.loggedExpressions(in: source) {
                let names = NoTextInLogsTests.identifiers(expression)
                #expect(
                    names.isDisjoint(with: ["key", "sentence", "samples", "piece", "chunk", "request", "body", "data"]),
                    "\(file.lastPathComponent) logs \(expression)")
            }
        }
    }
}

/// Switching voices between answers: each answer gets the voice picked when it's asked.
@MainActor
@Suite struct VoiceChoiceTests {
    private final class Keys: KeyStore, @unchecked Sendable {
        // @unchecked: tests only, used from the main actor.
        var keys: [String: String] = [:]
        func key(for account: String) -> String? { keys[account] }
        func setKey(_ key: String?, for account: String) throws { keys[account] = key }
    }

    private func fresh() -> (AssistantSettings, Keys) {
        let suite = "morse-voice-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let keys = Keys()
        return (AssistantSettings(defaults: defaults, keys: keys), keys)
    }

    @Test("This Mac's voice out of the box; Fish Audio only once picked and given a key")
    func switching() throws {
        let (settings, keys) = fresh()
        #expect(settings.voice == .mac && settings.makeCloudVoice() == nil)
        settings.voice = .fishAudio
        #expect(!settings.hasVoiceKey && settings.makeCloudVoice() == nil)
        try settings.setVoiceKey("  sk-fish-abc \n")
        #expect(keys.keys["fish-audio"] == "sk-fish-abc" && settings.hasVoiceKey)
        #expect(settings.makeCloudVoice()?.name == "Fish Audio")
        settings.voice = .mac
        #expect(settings.makeCloudVoice() == nil)
        settings.voice = .fishAudio
        #expect(settings.makeCloudVoice() != nil)
        try settings.removeVoiceKey()
        #expect(keys.keys["fish-audio"] == nil && settings.makeCloudVoice() == nil)
    }

    @Test("The voice picked and its ID are remembered")
    func remembered() {
        let suite = "morse-voice-remembered-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let first = AssistantSettings(defaults: defaults, keys: Keys())
        first.voice = .fishAudio
        first.fishVoice = "abc"
        let again = AssistantSettings(defaults: defaults, keys: Keys())
        #expect(again.voice == .fishAudio && again.fishVoice == "abc")
        defaults.removePersistentDomain(forName: suite)
    }

    @Test("The Fish Audio key has its own Keychain item, apart from the models' keys")
    func ownItem() throws {
        let (settings, keys) = fresh()
        settings.voice = .fishAudio
        try settings.setVoiceKey("sk-fish")
        settings.brain = .cloud
        #expect(!settings.hasKey)
        #expect(keys.keys.keys.sorted() == ["fish-audio"])
    }
}

/// This Mac's voice, standing in: one sample per character, and a list of what it said.
private final class SayingVoice: TextToSpeech {
    let name = "Mac"
    let said = Mutex<[String]>([])
    func speak(_ sentence: String) async throws -> SpokenAudio {
        said.withLock { $0.append(sentence) }
        return SpokenAudio(samples: Array(repeating: 0.1, count: sentence.count), sampleRate: 24_000)
    }
}

/// A model that writes `pieces` at once.
private struct Writes: Assistant {
    let name = "Fake"
    let pieces: [String]
    init(_ pieces: [String]) { self.pieces = pieces }
    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            for piece in pieces { continuation.yield(piece) }
            continuation.finish()
        }
    }
}

/// Records each piece it's asked to play, and stops.
private final class PlayedPieces: AudioOutput {
    let played = Mutex<[Int]>([])
    let stops = Mutex(0)
    func play(_ audio: SpokenAudio) async throws { played.withLock { $0.append(audio.samples.count) } }
    func drain() async {}
    func stop() async { stops.withLock { $0 += 1 } }
}
