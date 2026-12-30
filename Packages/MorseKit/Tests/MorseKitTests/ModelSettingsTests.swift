import Foundation
import Testing

@testable import MorseModels
@testable import MorseSpeech

@MainActor @Suite struct ModelSettingsTests {
    let store = TestFolder()

    @Test("Local models and Speech to text list every speech model once, in the same order")
    func rows() {
        let rows = LocalModelOption.speechOptions
        #expect(
            rows.map(\.title) == [
                "Parakeet Unified", "Parakeet Clean", "Parakeet Verbatim", "Parakeet Ultra", "Cohere Nano", "TinyASR",
            ])
        #expect(ProviderFixture().providers.options(.onDevice, for: .speech) == rows.compactMap(\.choice))
        #expect(Set(rows.map(\.asset)).count == rows.count)
        #expect(rows.allSatisfy { $0.asset.bytes > 0 && $0.asset.source != nil })
        #expect(LocalAsset.text(.apple).source == nil)
    }

    @Test(
        "A mode saved by an earlier Morse comes back, and one saved now can be read by it",
        arguments: UltraMode.allCases)
    func savedMode(original: UltraMode) async throws {
        let ids: [UltraMode: String] = [.english: "parakeet-ultra", .multilingual: "parakeet-multilingual"]
        let fixture = ProviderFixture()
        fixture.defaults.set(ids[original], forKey: "speechModel")
        let loader = FakeLoader()
        let models = SpeechModels(defaults: fixture.defaults, loader: loader.load)
        #expect(models.chosen == .ultra)
        #expect(models.ultraMode == original)
        await models.start()
        #expect(models.activeID == ids[original])
        let take = try #require(models.engine)
        let next: UltraMode = original == .english ? .multilingual : .english
        // Switching never loads the engine again.
        await loader.fail(.ultra)
        models.setUltraMode(next)
        #expect(models.chosen == .ultra && models.active == .ultra)
        #expect(models.loading == nil && models.failure == nil)
        #expect(models.activeID == ids[next])
        #expect(fixture.defaults.string(forKey: "speechModel") == ids[next])
        #expect(fixture.defaults.string(forKey: "parakeetUltraMode") == next.rawValue)
        // A take that already started keeps its mode.
        #expect(take.style.rules.isEmpty == (original == .multilingual))
        #expect(try #require(models.engine).style.rules.isEmpty == (next == .multilingual))
        let reopened = SpeechModels(defaults: fixture.defaults, loader: loader.load)
        #expect(reopened.chosen == .ultra && reopened.ultraMode == next)
    }

    @Test("Morse up to 0.3.6 saved Multilingual only as the choice: it outlives picking another model")
    func savedModeOutlivesTheChoice() async {
        let fixture = ProviderFixture()
        fixture.defaults.set("parakeet-multilingual", forKey: "speechModel")
        let loader = FakeLoader()
        let models = SpeechModels(defaults: fixture.defaults, loader: loader.load)
        await models.start()
        #expect(models.engine?.name == "Parakeet Multilingual")
        await models.choose(.clean)
        let reopened = SpeechModels(defaults: fixture.defaults, loader: loader.load)
        await reopened.choose(.ultra)
        #expect(reopened.ultraMode == .multilingual)
        #expect(fixture.defaults.string(forKey: "speechModel") == "parakeet-multilingual")
    }

    @Test("Setting an inactive Ultra mode leaves the default running and persists across restarts")
    func inactiveMode() async {
        let fixture = ProviderFixture()
        let loader = FakeLoader()
        let models = SpeechModels(defaults: fixture.defaults, loader: loader.load)
        await models.start()
        #expect(models.ultraMode == .english)
        models.setUltraMode(.multilingual)
        #expect(models.active == .standard)
        #expect(models.chosen == .standard)
        let reopened = SpeechModels(defaults: fixture.defaults, loader: loader.load)
        #expect(reopened.ultraMode == .multilingual)
        #expect(reopened.chosen == .standard)
        await reopened.choose(.ultra)
        #expect(reopened.activeID == "parakeet-multilingual")
        #expect(fixture.defaults.string(forKey: "speechModel") == "parakeet-multilingual")
    }

    @Test("What a row says follows what was picked beside it")
    func summaries() {
        let models = SpeechModels(defaults: ProviderFixture().defaults, loader: FakeLoader().load)
        #expect(models.summary(of: .ultra, ready: false) == "English and Multilingual modes")
        #expect(models.summary(of: .ultra, ready: true) == "Formats numbers & code")
        models.setUltraMode(.multilingual)
        #expect(models.summary(of: .ultra, ready: true) == "Works with 25 languages")
        #expect(models.summary(of: .cohereNano, ready: true) == "Fast speech and code terms")
        models.cohereLanguage = .japanese
        #expect(models.summary(of: .cohereNano, ready: false) == "Listens for Japanese")
        #expect(models.summary(of: .clean, ready: true) == "Skips fillers and repeats")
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
        #expect(library.download(.text(.apple)) == nil)
        await library.refresh { [.text(.apple), .speech(.ultra), .appSearch] }
        let selected = LocalModelUse(
            chosen: .ultra, active: nil, loading: nil, cleanup: .off(.cleanup))
        #expect(!library.canRemove(.speech(.ultra), inUse: selected))
        #expect(!library.canRemove(.appSearch, inUse: selected))
        library.searchEnabled = false
        #expect(library.canRemove(.appSearch, inUse: selected))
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
