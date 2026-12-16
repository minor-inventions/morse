import Foundation
import MorseCore
import Testing

@testable import MorseModels
@testable import MorseSpeech

@Suite @MainActor struct LocalLibraryTests {
    @Test("Files visible during verification cannot mark a failed download ready or block its retry")
    func verifying() async throws {
        let verification = AsyncStream<Void>.makeStream()
        let asset = LocalAsset.text(.qwen)
        let library = LocalLibrary { _, _ in
            for await _ in verification.stream {}
            throw CleanupError.localUnavailable
        }
        defer { verification.continuation.finish() }
        let job = try #require(library.download(asset))
        await library.refresh { [asset, .voice(.kokoro)] }
        #expect(library.ready == [.voice(.kokoro)])
        verification.continuation.finish()
        await job.value
        #expect(library.failure == asset)
        #expect(!library.ready.contains(asset))
        let retry = try #require(library.download(asset))
        await retry.value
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

    @Test("Starting Assistant discloses its first voice download only when it will actually happen")
    func firstVoice() {
        let assistant = ProviderChoice.assistant(.init(connection: .openAI, modelID: "test"))
        let choices = [assistant, ProviderChoice.voice(.kokoro)]
        func review(skipping: Set<ProviderTask>, installed: Bool = false) -> ModelPlan {
            ModelPlan(choices, excluding: skipping, voiceOnStart: .kokoro, ready: { _ in installed })
        }
        #expect(review(skipping: [.voice]).automaticVoice == .voice(.kokoro))
        #expect(review(skipping: [.voice], installed: true).automaticVoice == nil)
        #expect(review(skipping: [.assistant]).automaticVoice == nil)
        let replacing = review(skipping: [])
        #expect(replacing.automaticVoice == nil)
        #expect(replacing.downloads == [.voice(.kokoro)])
    }

    @Test("The review needs each download once and unchecked tasks never block or change another choice")
    func review() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let choices = settings.recommended(from: .onDevice, appleAvailable: false)
        let missing = ModelPlan(choices, excluding: [.speech], ready: { _ in false })
        #expect(missing.downloads == [.text(.qwen), .voice(.kokoro)])
        #expect(missing.validated(using: settings) == nil)
        let checked = ModelPlan(choices, excluding: [.cleanup, .assistant], ready: { _ in true })
        #expect(checked.downloads.isEmpty)
        let changes = try #require(checked.validated(using: settings))
        #expect(Set(changes.map(\.task)) == [.speech, .voice])
        let empty = ModelPlan(choices, excluding: Set(ProviderTask.allCases), ready: { _ in true })
        #expect(empty.validated(using: settings) == nil)
        #expect(!settings.cleanup.enabled && !settings.assistant.isOn)
    }

    @Test("A stale credential blocks the whole review. Applying voice precedes starting the assistant.")
    func stale() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        let choices = settings.recommended(from: .api(.openAI)) + [.voice(.kokoro)]
        let plan = ModelPlan(choices, excluding: [.cleanup], ready: { _ in true })
        #expect(plan.validated(using: settings)?.map(\.task) == [.voice, .assistant])
        try settings.saveKey(nil, for: .api(.openAI))
        #expect(plan.validated(using: settings) == nil)
        #expect(!settings.cleanup.enabled && !settings.assistant.isOn)
    }

    @Test("Both text jobs share a single verified download. A download alone leaves preferences alone")
    func downloads() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let library = LocalLibrary { asset, progress in
            #expect(asset == .text(.qwen))
            progress(0.7)
            progress(0.2)
        }
        let list = settings.recommended(from: .onDevice, appleAvailable: false)
        #expect(list.compactMap(\.asset) == [.speech(.clean), .text(.qwen), .text(.qwen), .voice(.kokoro)])
        #expect(LocalAsset.text(.qwen).bytes == 925_748_053)
        #expect(LocalAsset.text(.apple).bytes == 0)
        #expect(ProviderChoice.speech(.ultra).asset == ProviderChoice.speech(.multilingual).asset)
        let job = try #require(library.download(.text(.qwen)))
        #expect(library.download(.text(.qwen)) == nil)
        await job.value
        #expect(library.ready.contains(.text(.qwen)))
        #expect(library.active == nil)
        #expect(!settings.assistant.isOn && !settings.cleanup.enabled)
        #expect(library.download(.text(.qwen)) == nil)
    }

    @Test("Interrupted or failed downloads offer retry and never appear ready")
    func cancelled() async throws {
        let asset = LocalAsset.voice(.kokoro)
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
