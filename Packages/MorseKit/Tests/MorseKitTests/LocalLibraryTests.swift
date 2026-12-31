import Foundation
import MorseCore
import MorseModelCore
import Testing

@testable import MorseModels
@testable import MorseSpeech

@Suite @MainActor struct LocalLibraryTests {
    @Test("Files visible during verification cannot mark a failed download ready or block its retry")
    func verifying() async throws {
        let verification = AsyncStream<Void>.makeStream()
        let asset = LocalAsset.text(.downloaded)
        let library = LocalLibrary { _, _ in
            for await _ in verification.stream {}
            throw CleanupError.localUnavailable
        }
        var results: [LocalLibrary.TransferResult] = []
        library.onDownload = { _ in { results.append($0) } }
        defer { verification.continuation.finish() }
        let job = try #require(library.download(asset))
        await library.refresh { [asset, .speech(.ultra)] }
        #expect(library.ready == [.speech(.ultra)])
        verification.continuation.finish()
        await job.value
        #expect(library.failure == asset)
        #expect(!library.ready.contains(asset))
        let retry = try #require(library.download(asset))
        await retry.value
        #expect(results == [.failed, .failed])
    }

    @Test("A failed text load is evicted even after its only waiter leaves")
    func abandonedLoad() async throws {
        let folder = TestFolder()
        let text = DownloadedText(store: folder.url)
        let first = await text.load()
        // The cancelled request never observes a load error. Eviction belongs to the load.
        let waiter = Task { _ = try await waitForSharedModelWork(first) }
        waiter.cancel()
        await #expect(throws: CancellationError.self) { try await waiter.value }
        guard case .failure = await first.result else {
            Issue.record("Loaded a model from an empty directory")
            return
        }
        let next = await text.load()
        #expect(first != next)
        _ = await next.result
    }

    @Test("Legacy Gemma and Qwen cleanup selections resolve to OpenWhispr")
    func savedID() {
        #expect(LocalTextModel(rawValue: "gemma-4-e2b-it-4bit") == .downloaded)
        #expect(LocalTextModel.downloaded.rawValue.hasPrefix("openwhispr-"))
        #expect(LocalTextModel(rawValue: "qwen3-1.7b-4bit") == .downloaded)
        #expect(LocalTextModel(rawValue: "qwen3.5-2b") == nil)
    }

    @Test("Legacy weights survive migration and only Gemma can serve general tasks")
    func replacing() throws {
        let folder = TestFolder()
        let text = DownloadedText(store: folder.url)
        try place(.qwen3, in: folder.url)
        #expect(!text.isInstalled)
        try place(.standard, in: folder.url)
        #expect(text.isInstalled)
        #expect(DownloadedText(store: folder.url, weights: .qwen3).isInstalled)
    }

    @Test("A Mac with legacy cleanup downloads OpenWhispr at launch until it lands or is cancelled")
    func replaceDownloadedText() async throws {
        let defaults = try #require(UserDefaults(suiteName: "morse-tests-\(UUID().uuidString)"))
        let library = LocalLibrary(replacing: { true }) { asset, _ in #expect(asset == .text(.downloaded)) }
        #expect(library.replaceDownloadedText(inUse: false, defaults: defaults) == nil)
        let job = try #require(library.replaceDownloadedText(inUse: true, defaults: defaults))
        await job.value
        #expect(library.ready.contains(.text(.downloaded)))
        let current = LocalLibrary(replacing: { false }) { _, _ in Issue.record("Downloaded without Qwen3") }
        #expect(current.replaceDownloadedText(inUse: true, defaults: defaults) == nil)

        // A failure tries again at the next launch, three launches in all.
        defaults.removeObject(forKey: LocalLibrary.replaceAttempts)
        let failing = LocalLibrary(replacing: { true }) { _, _ in throw URLError(.notConnectedToInternet) }
        for _ in 1...3 {
            let attempt = try #require(failing.replaceDownloadedText(inUse: true, defaults: defaults))
            await attempt.value
            #expect(failing.failure == .text(.downloaded))
        }
        #expect(!defaults.bool(forKey: LocalLibrary.keepReplaced))
        #expect(failing.replaceDownloadedText(inUse: true, defaults: defaults) == nil)
        defaults.removeObject(forKey: LocalLibrary.replaceAttempts)
        let cancelled = LocalLibrary(replacing: { true }) { _, _ in
            // timing-ok: cancelled at once; the sleep only keeps the fake download open until then.
            try await Task.sleep(for: .seconds(60))
        }
        let pending = try #require(cancelled.replaceDownloadedText(inUse: true, defaults: defaults))
        cancelled.cancel()
        await pending.value
        #expect(defaults.bool(forKey: LocalLibrary.keepReplaced))
        #expect(cancelled.replaceDownloadedText(inUse: true, defaults: defaults) == nil)
    }

    /// Files of the pinned sizes, without their bytes: enough for `isPresent`, never for loading.
    private func place(_ weights: TextWeights, in store: URL) throws {
        let folder = store.appending(path: weights.pinned.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (path, file) in weights.pinned.files {
            let url = folder.appending(path: path)
            #expect(FileManager.default.createFile(atPath: url.path, contents: nil))
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: UInt64(file.size))
            try handle.close()
        }
    }

    @Test("The review needs each download once and unchecked tasks never block or change another choice")
    func review() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let choices = settings.recommended(from: .onDevice, appleAvailable: false)
        let missing = ModelPlan(choices, ticks: [.speech: false], ready: { _ in false })
        #expect(missing.downloads == [.text(.downloaded)])
        #expect(missing.validated(using: settings) == nil)
        let checked = ModelPlan(choices, ticks: [.cleanup: false], ready: { _ in true })
        #expect(checked.downloads.isEmpty)
        let changes = try #require(checked.validated(using: settings))
        #expect(Set(changes.map(\.task)) == [.speech, .summaries])
        let empty = ModelPlan(
            choices, ticks: Dictionary(uniqueKeysWithValues: ProviderTask.allCases.map { ($0, false) }),
            ready: { _ in true })
        #expect(empty.validated(using: settings) == nil)
        #expect(!settings.cleanup.enabled)
    }

    @Test func localDefaultsExplainWhenMeetingsWillOnlyHaveTranscripts() {
        let settings = ProviderFixture().providers
        let changes = settings.recommended(from: .onDevice, appleAvailable: false).filter { $0.task != .speech }
        let both = ModelPlan(changes, ticks: [:], ready: { _ in false })
        #expect(both.downloads == [.text(.downloaded)])
        #expect(both.localNote(hasWriter: false)?.contains("transcripts only") == true)
        #expect(both.localNote(hasWriter: true) == "These tasks run on this Mac.")
        let cleanup = ModelPlan(changes, ticks: [.summaries: false], ready: { _ in false })
        #expect(cleanup.downloads == [.text(.downloaded)])
        #expect(cleanup.localNote(hasWriter: false) == "These tasks run on this Mac.")
    }

    @Test("A stale credential blocks the whole review.")
    func stale() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        let choices = settings.recommended(from: .api(.openAI))
        let plan = ModelPlan(choices, ticks: [:], ready: { _ in true })
        #expect(plan.validated(using: settings)?.map(\.task) == [.cleanup])
        try settings.saveKey(nil, for: .api(.openAI))
        #expect(plan.validated(using: settings) == nil)
        #expect(!settings.cleanup.enabled)
    }

    @Test("The text model is one verified download. A download alone leaves preferences alone")
    func downloads() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let library = LocalLibrary { asset, progress in
            #expect(asset == .text(.downloaded))
            progress(0.7)
            progress(0.2)
        }
        let list = settings.recommended(from: .onDevice, appleAvailable: false)
        #expect(list.compactMap(\.asset) == [.speech(.standard), .text(.downloaded)])
        #expect(LocalAsset.text(.downloaded).bytes == 529_297_728)
        #expect(LocalAsset.gemma.bytes == 3_582_866_859)
        #expect(LocalModelOption.gemma.choice == nil)
        #expect(LocalAsset.text(.apple).bytes == 0)
        let job = try #require(library.download(.text(.downloaded)))
        #expect(library.download(.text(.downloaded)) == nil)
        await job.value
        #expect(library.ready.contains(.text(.downloaded)))
        #expect(library.active == nil)
        #expect(!settings.cleanup.enabled)
        #expect(library.download(.text(.downloaded)) == nil)
    }

    @Test("Interrupted or failed downloads offer retry and never appear ready")
    func cancelled() async throws {
        let asset = LocalAsset.speech(.ultra)
        let library = LocalLibrary { _, _ in
            try Task.checkCancellation()
            throw URLError(.notConnectedToInternet)
        }
        let job = try #require(library.download(asset))
        library.cancel()
        await job.value
        #expect(library.ready.isEmpty && library.failure == nil)
        let retry = try #require(library.download(asset))
        await retry.value
        #expect(library.ready.isEmpty && library.failure == asset)
        #expect(library.active == nil)
    }
}
