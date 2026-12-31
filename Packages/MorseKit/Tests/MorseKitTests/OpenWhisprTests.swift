import Foundation
import Testing

@testable import MorseDictation
@testable import MorseModels
@testable import MorseShell
@testable import MorseSpeech

@Suite @MainActor struct OpenWhisprTests {
    @Test func separateRoles() throws {
        let fixture = ProviderFixture()
        let installed = LocalTextTests.Engine(isInstalled: true)
        let notes = ProviderSettings(defaults: fixture.defaults, keys: fixture.keys, localText: installed)
        #expect(!notes.selectLocalCleanup(.downloaded))
        #expect(notes.localWriters.first?.id == "gemma-4-e2b-it-4bit")
        notes.cleanup.use(.onDevice, model: "gemma-4-e2b-it-4bit")
        #expect(notes.current(.cleanup, speech: .standard) == .localCleanup(.downloaded))
        #expect(notes.problem(for: .cleanup) == "Download OpenWhispr Text Edit 0.8B")
        let dictation = ProviderSettings(defaults: fixture.defaults, keys: fixture.keys, cleaner: installed)
        #expect(dictation.cleanup.forDictation?.name == LocalTextModel.downloaded.name)
        #expect(!dictation.localWriters.contains { $0.name == LocalTextModel.downloaded.name })
        #expect(!dictation.localWriters.contains { $0.name == TextWeights.standard.name })
        #expect(!(dictation.cleanup.revisionEngine is LocalTextTests.Engine))
    }

    @Test(arguments: ["", "one\ntwo", "one\rtwo", "a\0b", String(repeating: "é", count: 2049)])
    func invalidFrames(_ text: String) async {
        let engine = OpenWhispr(store: TestFolder().url)
        await #expect(throws: CleanupError.unusable) {
            try await engine.generate(instructions: "", prompt: text, limit: 512) { _ in
                Issue.record("Unexpected output")
            }
        }
    }

    @Test func warmWorkerAndTimeout() async throws {
        let folder = TestFolder()
        let helper = folder.url.appending(path: "helper")
        let directory = folder.url.appending(path: "test")
        let model = directory.appending(path: PinnedModel.editFile)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("weights".utf8).write(to: model)
        let pin = PinnedModel(
            repo: "", revision: "", folder: "test",
            files: [
                PinnedModel.editFile: .init(7, try #require(PinnedModel.sha256(of: model)))
            ])
        let script = """
            #!/bin/sh
            [ "$#" = 1 ] && [ -f "$1" ] || exit 1
            count=0
            while IFS= read -r line; do
                count=$((count + 1))
                case "$line" in
                    Hello) echo Hello ;;
                    block) read -r next ;;
                    empty) echo ;;
                    *) echo "$count" ;;
                esac
            done
            """
        try script.write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        let engine = OpenWhispr(store: folder.url, helper: helper, pin: pin)
        await engine.prewarm()
        try #require(engine.isReady)
        try await engine.generate(instructions: "", prompt: "second", limit: 512) { piece in
            #expect(piece == "2")
        }
        await #expect(throws: CleanupError.unusable) {
            try await engine.generate(instructions: "", prompt: "empty", limit: 512) { _ in Issue.record("Empty reply")
            }
        }
        await #expect(throws: CleanupError.timeout) {
            try await withTimeout(.milliseconds(100), .real) {
                try await engine.generate(instructions: "", prompt: "block", limit: 512) { _ in
                    Issue.record("Late reply")
                }
            }
        }
        try await engine.generate(instructions: "", prompt: "restart", limit: 512) { piece in
            #expect(piece == "1")
        }
        try Data("changed".utf8).write(to: model)
        await #expect(throws: CleanupError.localUnavailable) {
            try await engine.generate(instructions: "", prompt: "changed", limit: 512) { _ in
                Issue.record("Unverified model")
            }
        }
        #expect(FileManager.default.fileExists(atPath: model.path))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MORSE_CLEANER_AUDIO"] == "1"))
    func spokenCleanup() async throws {
        let env = ProcessInfo.processInfo.environment
        let store = URL(fileURLWithPath: try #require(env["MORSE_TEXT_STORE"]))
        let helper = URL(fileURLWithPath: try #require(env["MORSE_CLEANER"]))
        let engine = OpenWhispr(store: store, helper: helper)
        let fixture = ProviderFixture()
        let settings = ProviderSettings(defaults: fixture.defaults, keys: fixture.keys, cleaner: engine)
        try #require(settings.selectLocalCleanup(.downloaded))
        try #require(await settings.cleanup.prewarmLocal())
        let cleanup = try #require(settings.cleanup.forDictation)
        #expect(try await cleanup.clean("um where is the station") == "Where is the station?")
        let speech = try await CohereSpeech.load(store: store) { _ in }
        let samples = try spokenSamples("Book the room for Monday, I meant Thursday morning.")
        let pipeline = Pipeline(speech: speech, starter: .starter, cleanup: cleanup)
        for _ in 0..<3 {
            let start = ContinuousClock.now
            let result = try await pipeline.run(samples, context: Context(place: .prose), mode: .clean)
            print("Audio to paste-ready: \(start.duration(to: .now)), cleanup: \(String(describing: result.cleanup))")
            #expect(result.outcome == .paste("Book the room for Thursday morning."))
            guard case .cleaned = result.cleanup else {
                Issue.record("Speech did not exercise the cleanup model")
                return
            }
        }
    }
}
