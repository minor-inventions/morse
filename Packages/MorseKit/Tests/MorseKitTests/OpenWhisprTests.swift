import Foundation
import Observation
import Synchronization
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

    private func fixture(in folder: TestFolder) throws -> (helper: URL, pin: PinnedModel, model: URL) {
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
                    fail) exit 1 ;;
                    empty) echo ;;
                    *) echo "$count" ;;
                esac
            done
            """
        try script.write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        return (helper, pin, model)
    }

    @Test func aDiscardedWorkersDeadlineCannotEvictItsReplacement() async throws {
        let folder = TestFolder()
        let (helper, pin, _) = try fixture(in: folder)
        let queue = DispatchQueue(label: "test.idle")
        let deadlines = Mutex<[DispatchGroup]>([])
        let engine = OpenWhispr(
            store: folder.url, helper: helper, pin: pin,
            scheduleIdle: { item in
                let deadline = DispatchGroup()
                deadline.enter()
                deadline.notify(queue: queue, work: item)
                deadlines.withLock { $0.append(deadline) }
            })
        await engine.prewarm()
        await #expect(throws: CleanupError.unusable) {
            try await engine.generate(instructions: "", prompt: "fail", limit: 512) { _ in }
        }
        let discarded = deadlines.withLock { $0 }
        await engine.prewarm()
        #expect(engine.isReady)
        for deadline in discarded { deadline.leave() }
        queue.sync {}
        #expect(engine.isReady)
        try await engine.generate(instructions: "", prompt: "still warm", limit: 512) { piece in
            #expect(piece == "2")
        }
        for deadline in deadlines.withLock({ $0.dropFirst(discarded.count) }) { deadline.leave() }
        queue.sync {}
        #expect(!engine.isReady)
    }

    @Test func rejectedWeightsStayUnavailableUntilTheFileChanges() async throws {
        let folder = TestFolder()
        let (helper, pin, model) = try fixture(in: folder)
        let checks = Mutex(0)
        let engine = OpenWhispr(
            store: folder.url, helper: helper, pin: pin,
            digest: { url in
                checks.withLock { $0 += 1 }
                return PinnedModel.sha256(of: url)
            })
        try Data("changed".utf8).write(to: model)
        #expect(engine.isInstalled)
        await engine.prewarm()
        #expect(!engine.isInstalled)
        await engine.prewarm()
        #expect(checks.withLock { $0 } == 1)
        #expect(!engine.isReady)
        try Data("weights".utf8).write(to: model, options: .atomic)
        #expect(engine.isInstalled)
        await engine.prewarm()
        #expect(checks.withLock { $0 } == 2)
        #expect(engine.isReady)
    }

    @Test func selectedModelCanBeRepairedAfterASameSizeMismatch() async throws {
        let folder = TestFolder()
        let (helper, pin, model) = try fixture(in: folder)
        let checks = Mutex(0)
        let engine = OpenWhispr(
            store: folder.url, helper: helper, pin: pin,
            digest: { url in
                checks.withLock { $0 += 1 }
                return PinnedModel.sha256(of: url)
            })
        let asset = LocalAsset.text(.downloaded)
        let account = ProviderFixture()
        let settings = ProviderSettings(defaults: account.defaults, keys: account.keys, cleaner: engine)
        let written = AsyncStream<Void>.makeStream()
        let verifying = AsyncStream<Void>.makeStream()
        let library = LocalLibrary(cleaner: engine) { requested, _ in
            defer { written.continuation.finish() }
            #expect(requested == asset)
            try await engine.prepare { download in
                #expect(download.files.map(\.path) == [PinnedModel.editFile])
                #expect(checks.withLock { $0 } == 1)
                try Data("weights".utf8).write(to: model, options: .atomic)
                written.continuation.yield()
                for await _ in verifying.stream {}
            }
        }
        try #require(settings.selectLocalCleanup(.downloaded))
        await library.refresh { [asset] }
        let changed = Mutex(false)
        withObservationTracking {
            #expect(library.ready.contains(asset))
        } onChange: {
            changed.withLock { $0 = true }
        }
        try Data("changed".utf8).write(to: model, options: .atomic)
        #expect(await settings.cleanup.prewarmLocal() == false)
        #expect(changed.withLock { $0 })
        #expect(!library.ready.contains(asset))
        await library.refresh { [asset] }
        #expect(!library.ready.contains(asset))
        #expect(library.needsRepair(asset))
        #expect(settings.usesDownloadedText)
        #expect(settings.problem(for: .cleanup) != nil)
        let repair = try #require(library.download(asset))
        for await _ in written.stream { break }
        #expect(!library.ready.contains(asset))
        verifying.continuation.finish()
        await repair.value
        #expect(checks.withLock { $0 } == 2)
        #expect(library.ready.contains(asset))
        #expect(!library.needsRepair(asset))
        #expect(settings.usesDownloadedText)
        #expect(settings.problem(for: .cleanup) == nil)
        #expect(await settings.cleanup.prewarmLocal())
    }

    @Test func warmWorkerAndTimeout() async throws {
        let folder = TestFolder()
        let (helper, pin, model) = try fixture(in: folder)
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
