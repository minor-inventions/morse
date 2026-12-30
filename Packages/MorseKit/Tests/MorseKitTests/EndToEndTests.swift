import Foundation
import MorseEval
import MorseText
import Testing

@testable import MorseSpeech

/// Has macOS `say` speak a prompt, then transcribes it with the real models.
/// Slow (downloads ~730 MB for the default, ~400 MB for Parakeet Clean and ~570 MB for Cohere Nano, the first time), so it only runs with MORSE_E2E=1:
/// `just test-e2e`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_E2E"] == "1"), .serialized)
struct EndToEndTests {
    private let scratch = TestFolder()

    @Test("A benchmark clip is reusable only for the same words, voice and speed")
    func benchmarkClips() throws {
        let url = scratch.url.appendingPathComponent("set.json")
        let prompt = Prompt(id: "task", say: "Open the editor.", audio: nil, expected: "", codeWords: [])
        var set = TestSet(name: "custom", voices: ["Daniel"], prompts: [prompt])
        func clip() throws -> URL {
            try #require(try set.prepareClip(at: 0, in: url, scratch: scratch.url, reuse: true))
        }
        let normal = try clip()
        set.rate = 300
        let fast = try clip()
        set.voices = ["Samantha"]
        let otherVoice = try clip()
        set.prompts[0].say = "Run the tests."
        let newText = try clip()
        #expect(Set([normal, fast, otherVoice, newText]).count == 4)
        #expect(newText.lastPathComponent == "task.wav")
        #expect(try clip() == newText)
    }

    @Test func tinyASR() async throws {
        let samples = try spokenSamples("Open the window and bring me a glass of water.")
        let engine: any SpeechToText = try await TinySpeech.load(store: scratch.url) { _ in }
        let heard = try await engine.transcribe(samples, words: .init(parsing: "window -> Window"))
        #expect(heard.lowercased().contains("water"))
        #expect(try await engine.transcribe([]).isEmpty)
        let cached = try await TinySpeech.load(store: scratch.url) { step in
            #expect(!step.downloading)
        }
        #expect(try await cached.transcribe(samples).lowercased().contains("window"))
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await cached.transcribe(samples)
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        let folder = scratch.url.appending(path: PinnedModel.tinyASR.folder)
        try ModelRemoval.delete([(.tinyASR, folder)])
        #expect(!PinnedModel.tinyASR.isPresent(in: folder))
    }

    @Test func transcribesASpokenPrompt() async throws {
        let said = "Refactor the use effect hook in the React component and open a PR on GitHub."
        let samples = try spokenSamples(said)

        let speech = try await SpeechEngines.loader(.standard) { _ in }
        _ = try await speech.transcribe(samples)  // first run warms up
        let started = ContinuousClock.now
        let heard = try await speech.transcribe(samples)
        let took = started.duration(to: .now)
        print("said:  \(said)\nheard: \(heard)\ntook:  \(took)")

        let lower = heard.lowercased()
        #expect(lower.contains("react") && lower.contains("github"))
        #expect(took < .seconds(1))
    }

    @Test("Parakeet Unified drops “um”s, and an abrupt or very short take keeps its last word")
    func unified() async throws {
        let speech = try await UnifiedSpeech.load { _ in }
        let ums = try await speech.transcribe(spokenSamples("So, um, I think we should, um, ship it today."))
        #expect(!words(ums).contains("um") && words(ums).contains("today"))
        let short = try spokenSamples("Push the branch.")
        let end = short.lastIndex { abs($0) > 0.01 } ?? short.endIndex
        #expect(words(try await speech.transcribe(Array(short[..<end]))) == ["push", "the", "branch"])
        #expect(Hesitations.removed(from: ums) == ums)
        // The engine refuses this word, and the take still arrives.
        let refused = WordList(parsing: "the <blank> token -> BLANK")
        #expect(words(try await speech.transcribe(short, words: refused)) == ["push", "the", "branch"])
    }

    @Test("Verbatim keeps the \"um\"s that Clean drops")
    func verbatimKeepsFillers() async throws {
        let samples = try spokenSamples("So, um, I think we should, um, ship it today.")
        let clean = try await ParakeetSpeech.load(.clean).transcribe(samples)
        let verbatim = try await ParakeetSpeech.load(.verbatim).transcribe(samples)
        print("clean:    \(clean)\nverbatim: \(verbatim)")
        #expect(!words(clean).contains("um"))
        #expect(words(verbatim).contains("um"))
    }

    @Test("Cohere Nano: loads, hears a prompt, and answers quickly once warm")
    func cohereTranscribes() async throws {
        let said = "Run pie test on test underscore pipeline dot pie, then open app model dot swift."
        let samples = try spokenSamples(said)
        let loadStarted = ContinuousClock.now
        let speech = try await SpeechEngines.loader(.cohereNano) { _ in }
        let load = loadStarted.duration(to: .now)
        var times: [Duration] = []
        var heard = ""
        for _ in 0..<20 {
            let started = ContinuousClock.now
            heard = try await speech.transcribe(samples)
            times.append(started.duration(to: .now))
        }
        times.sort()
        print("said:  \(said)\nheard: \(heard)\nload \(load), p50 \(times[10]), p95 \(times[19])")
        #expect(heard.lowercased().contains("pipeline"))
        #expect(times[10] < .milliseconds(250))
    }

    @Test("Cohere Nano: memory stays flat over many dictations (Core ML's Cohere grew 11.7 MB each)")
    func cohereMemoryIsFlat() async throws {
        let clips = try [
            "Open app model dot swift and run the tests.",
            "The quarterly report is attached, and revenue grew eight percent, mostly from the new plan.",
            "Push the branch.",
        ].map(spokenSamples)
        let speech = try await CohereSpeech.load()
        for clip in clips { _ = try await speech.transcribe(clip) }
        let before = processMemoryMB()
        let count = 300
        for index in 0..<count { _ = try await speech.transcribe(clips[index % clips.count]) }
        let growth = (processMemoryMB() - before) / Double(count)
        print(
            "Cohere Nano: \(Int(before)) MB after warming up, \(String(format: "%.3f", growth)) MB more per dictation")
        #expect(growth < 0.5)
    }

    @Test("Switching engines gives the other one's memory back, and each still works after")
    func switchingGivesMemoryBack() async throws {
        let samples = try spokenSamples("Push the branch and open a pull request.")
        let start = processMemoryMB()
        var cohere: CohereSpeech? = try await CohereSpeech.load()
        _ = try await cohere?.transcribe(samples)
        let loaded = processMemoryMB()
        cohere = nil
        try await Task.sleep(for: .seconds(3))  // timing-ok: live end-to-end run, opt-in
        let released = processMemoryMB()
        let parakeet = try await ParakeetSpeech.load(.clean, boosting: false)
        let heard = try await parakeet.transcribe(samples)
        cohere = try await CohereSpeech.load()
        let again = try await cohere?.transcribe(samples) ?? ""
        print("footprint MB: start \(Int(start)), Cohere loaded \(Int(loaded)), let go \(Int(released))")
        #expect(released < loaded - 300)
        #expect(heard.lowercased().contains("branch") && again.lowercased().contains("branch"))
    }

    private func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
    }
}

/// Use one of the evaluation set’s English voices, independent of the Mac’s language.
func spokenSamples(_ text: String) throws -> [Float] {
    let wav = FileManager.default.temporaryDirectory.appendingPathComponent("morse-e2e-\(UUID()).wav")
    defer { try? FileManager.default.removeItem(at: wav) }
    try Clip.synthesize(text, voice: "Daniel", to: wav)
    return try Clip.read(wav)
}

/// What Activity Monitor calls this process's memory, GPU memory included, in MB.
func processMemoryMB() -> Double {
    var info = rusage_info_v4()
    let status = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    return status == 0 ? Double(info.ri_phys_footprint) / 1_048_576 : 0
}
