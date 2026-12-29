import Foundation
import Testing

@testable import MorseModels
@testable import MorseSpeech

@MainActor @Suite struct ModelSettingsTests {
    let store = TestFolder()

    @Test("Local models and Speech to text each show one Ultra row for either mode")
    func modes() {
        let multi = LocalModelOption.speech(.multilingual)
        let ultra = LocalModelOption.speech(.ultra)
        #expect(multi != ultra)
        #expect(multi.choice == .speech(.multilingual))
        #expect(ultra.choice == .speech(.ultra))
        #expect(multi.asset == ultra.asset)
        #expect(multi.asset.bytes > 0)
        #expect(LocalAsset.all.filter { $0 == ultra.asset }.count == 1)
        let fixture = ProviderFixture()
        for mode in [UltraMode.english, .multilingual] {
            let rows = LocalModelOption.speechOptions(ultraMode: mode)
            #expect(
                rows.map(\.title) == [
                    "Parakeet Clean", "Parakeet Verbatim", "Parakeet Ultra", "Cohere Nano", "TinyASR",
                ])
            #expect(rows.filter { $0.asset == ultra.asset } == [.speech(mode.model)])
            let choices = fixture.providers.options(.onDevice, for: .speech, ultraMode: mode)
            #expect(choices == rows.compactMap(\.choice))
            #expect(fixture.providers.label(.speech(mode.model)) == "Parakeet Ultra")
        }
        #expect(LocalAsset.text(.apple).source == nil)
        #expect(ultra.asset.source == multi.asset.source)
    }

    @Test("An existing Ultra choice selects its original mode without reloading the engine on switch")
    func savedMode() async throws {
        for original in [UltraMode.english, .multilingual] {
            let fixture = ProviderFixture()
            fixture.defaults.set(original.model.id, forKey: SpeechModels.key)
            let loader = FakeLoader()
            let models = SpeechModels(defaults: fixture.defaults, loader: loader.load)
            #expect(models.ultraMode == original)
            await models.start()
            let take = try #require(models.engine)
            let next: UltraMode = original == .english ? .multilingual : .english
            await loader.fail(next.model)
            models.setUltraMode(next)
            #expect(models.chosen == next.model)
            #expect(models.active == next.model)
            #expect(models.loading == nil)
            #expect(take.style.rules.isEmpty == (original == .multilingual))
            let switched = try #require(models.engine)
            #expect(switched.style.rules.isEmpty == (next == .multilingual))
            // The fake returns the name it was loaded with, even after a mode switch.
            let result = try await switched.transcribe([0.1], words: .empty)
            #expect(result == original.model.name)
            let reopened = SpeechModels(defaults: fixture.defaults, loader: loader.load)
            #expect(reopened.ultraMode == next)
            #expect(reopened.chosen == next.model)
            await models.choose(original.model)
            await models.choose(next.model)
            #expect(models.failure == nil)
            #expect(models.active == next.model)
        }
    }

    @Test("Setting an inactive Ultra mode leaves Clean running and persists across restarts")
    func inactiveMode() async {
        let fixture = ProviderFixture()
        let loader = FakeLoader()
        let models = SpeechModels(defaults: fixture.defaults, loader: loader.load)
        await models.start()
        #expect(models.ultraMode == .english)
        models.setUltraMode(.multilingual)
        #expect(models.active == .clean)
        #expect(models.chosen == .clean)
        let reopened = SpeechModels(defaults: fixture.defaults, loader: loader.load)
        #expect(reopened.ultraMode == .multilingual)
        #expect(reopened.chosen == .clean)
        await reopened.choose(reopened.ultraMode.model)
        #expect(reopened.active == .multilingual)
    }

    @Test("Cohere Nano listens for English until told otherwise, without loading again, and remembers")
    func cohereLanguage() async throws {
        let fixture = ProviderFixture()
        fixture.defaults.set(SpeechModel.cohereNano.id, forKey: SpeechModels.key)
        let models = SpeechModels(defaults: fixture.defaults) { _, _ in Polyglot() }
        await models.start()
        let english = try #require(models.engine)
        #expect(try await english.transcribe([0.1]) == "en")
        models.cohereLanguage = .japanese
        #expect(models.loading == nil)
        #expect(try await #require(models.engine).transcribe([0.1]) == "ja")
        // A take that already started keeps its language.
        #expect(try await english.transcribe([0.1]) == "en")
        let reopened = SpeechModels(defaults: fixture.defaults) { _, _ in Polyglot() }
        #expect(reopened.cohereLanguage == .japanese)
        // Another model isn't touched by it.
        let clean = SpeechModels(defaults: fixture.defaults) { _, _ in FixedSpeech(text: "plain") }
        await clean.choose(.clean)
        #expect(try await #require(clean.engine).transcribe([0.1]) == "plain")
    }

    @Test("Every language offered is one Cohere Nano knows")
    func cohereLanguages() {
        #expect(Set(SpokenLanguage.allCases.map(\.rawValue)) == Set(CohereSpeech.languages))
        #expect(SpokenLanguage.allCases.first == .english)
    }

    @Test("Removal rechecks shared files, active, loading and selected models")
    func protectedDownloads() async throws {
        let library = LocalLibrary { _, _ in Issue.record("unexpected download") }
        let use = LocalModelUse(
            chosen: .ultra, active: .clean, loading: .verbatim,
            cleanup: .localCleanup(.downloaded))
        let protected: Set<LocalAsset> = [
            .speech(.clean), .speech(.verbatim), .speech(.ultra),
            .text(.downloaded),
        ]
        #expect(use.protected == protected)
        #expect(library.download(.speech(.multilingual)) == nil)
        await library.refresh { [.text(.apple), .speech(.ultra), .appSearch] }
        let legacy = LocalModelUse(
            chosen: .multilingual, active: nil, loading: nil, cleanup: .off(.cleanup))
        #expect(!library.canRemove(.speech(.ultra), inUse: legacy))
        #expect(!library.canRemove(.appSearch, inUse: legacy))
        library.searchEnabled = false
        #expect(library.canRemove(.appSearch, inUse: legacy))
        #expect(throws: CocoaError.self) { try library.remove(.text(.apple), inUse: use) }
        let loading = LocalModelUse(
            chosen: .clean, active: nil, loading: .ultra,
            cleanup: .off(.cleanup))
        #expect(loading.protected.contains(.speech(.ultra)))
    }

    @Test("Deleting a download removes only its pinned files, even for multi-folder models")
    func files() throws {
        let a = try store.write("Voice/ANE/weights/model", "one")
        let b = try store.write("Pronunciation/model", "two")
        let keep = try store.write("Voice/ANE/unrelated", "keep")
        try ModelRemoval.delete([
            (pin("weights/model"), keep.deletingLastPathComponent()), (pin("model"), b.deletingLastPathComponent()),
        ])
        #expect(!FileManager.default.fileExists(atPath: a.path))
        #expect(!FileManager.default.fileExists(atPath: b.path))
        #expect(try String(contentsOf: keep, encoding: .utf8) == "keep")
    }

    @Test("Retrying a partial removal still removes the remaining manifest files")
    func partialRemoval() throws {
        let first = try store.write("Voice/first", "one")
        let second = try store.write("Voice/second", "two")
        let folder = first.deletingLastPathComponent()
        try FileManager.default.removeItem(at: first)
        try ModelRemoval.delete([(pin("first"), folder), (pin("second"), folder)])
        #expect(!FileManager.default.fileExists(atPath: second.path))
    }

    @Test("A symlinked folder rejects the entire removal before any file is deleted")
    func linkedFolder() throws {
        let a = try store.write("A/model", "one")
        let b = try store.write("Other/model", "two")
        let link = store.url.appending(path: "B")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: b.deletingLastPathComponent())
        #expect(throws: CocoaError.self) {
            try ModelRemoval.delete([(pin("model"), a.deletingLastPathComponent()), (pin("model"), link)])
        }
        #expect(try String(contentsOf: a, encoding: .utf8) == "one")
        #expect(try String(contentsOf: b, encoding: .utf8) == "two")
    }

    private func pin(_ path: String) -> PinnedModel {
        PinnedModel(repo: "test", revision: "fixture", folder: "test", files: [path: .init(3, "")])
    }

    @Test("An installed model stays idle until enabled and detaches immediately on disable")
    func toggle() async throws {
        var events = 0
        let index = AppIndex(onRemoval: { events += 1 }) { _ in }
        let library = LocalLibrary(appIndex: index) { _, _ in Issue.record("unexpected download") }
        library.searchEnabled = false
        await library.refresh { [.appSearch] }
        #expect(index.state == .idle)
        library.searchEnabled = true
        try await index.waitUntilReady()
        library.searchEnabled = false
        #expect(index.state == .idle)
        #expect(events == 1)
        #expect(library.ready.contains(.appSearch))
        library.searchEnabled = true
        try await index.waitUntilReady()
        #expect(index.state == .ready)
    }
}

/// Hears only which language it was told to listen for.
private struct Polyglot: PicksLanguage {
    var name = "Cohere Nano"
    var language = "none"
    func transcribe(_ samples: [Float]) async throws -> String { language }
    func speaking(_ language: String) -> any SpeechToText { Polyglot(language: language) }
}
