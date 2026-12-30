import Foundation
import MorseShell
import Testing

@testable import MorseSpeech

/// Macs that dictated with Parakeet Clean or Verbatim, which Morse no longer has.
@MainActor
@Suite struct RetiredModelsTests {
    let defaults = UserDefaults(suiteName: "morse-tests-\(UUID().uuidString)")!
    let loader = FakeLoader()
    let folder = TestFolder()
    var cache: URL { folder.url.appending(path: "Models") }

    func models(ultra: Bool) -> SpeechModels {
        SpeechModels(defaults: defaults, ultraInstalled: { ultra }, loader: loader.load)
    }

    @Test("With Ultra on the Mac it starts there, in the mode last picked, once", arguments: SpeechModels.retired)
    func ultra(saved: String) async {
        for mode in [nil, UltraMode.english, .multilingual] {
            defaults.set(saved, forKey: SpeechModels.key)
            defaults.set(mode?.rawValue, forKey: "parakeetUltraMode")
            defaults.set("ja", forKey: "cohereNanoLanguage")
            let models = models(ultra: true)
            await models.start()
            #expect(models.active == .ultra && models.chosen == .ultra)
            #expect(models.ultraMode == mode ?? .english)
            #expect(models.cohereLanguage == .japanese)
            #expect(defaults.string(forKey: SpeechModels.key) == (mode ?? .english).savedID)
        }
    }

    @Test("Without Ultra it downloads the default, in sight, and listens for English", arguments: SpeechModels.retired)
    func standard(saved: String) async {
        defaults.set(saved, forKey: SpeechModels.key)
        defaults.set("ja", forKey: "cohereNanoLanguage")
        await loader.hold(.cohereNano)
        let models = models(ultra: false)
        let start = Task { await models.start() }
        await loader.waitUntilStarted(.cohereNano)
        #expect(Pill.Download(loading: models.loading) == .downloading(0.5))
        #expect(defaults.string(forKey: SpeechModels.key) == "cohere-nano")
        await loader.release(.cohereNano)
        await start.value
        #expect(models.active == .cohereNano && models.cohereLanguage == .english)

        // Once: getting Ultra or picking a language afterwards changes nothing.
        models.cohereLanguage = .japanese
        let next = self.models(ultra: true)
        await next.start()
        #expect(next.active == .cohereNano && next.cohereLanguage == .japanese)
    }

    @Test("Offline, it says the model couldn't load, removes nothing, and tries again at the next launch")
    func offline() async throws {
        defaults.set("parakeet-clean", forKey: SpeechModels.key)
        let old = try download()
        await loader.fail(.cohereNano)
        let models = models(ultra: false)
        var results: [SpeechModels.LoadResult] = []
        models.onLoad = { _ in { results.append($0) } }
        await models.start()
        #expect(models.engine == nil && models.loading == nil)
        #expect(models.failure?.hasPrefix("Couldn't load Cohere Nano") == true)
        #expect(results == [.failed])
        #expect(SpeechModel.all.filter(models.needsLoad) == [.cohereNano])
        #expect(await remove(after: models) == .init())
        #expect(old.allSatisfy(exists))

        let next = SpeechModels(defaults: defaults, loader: FakeLoader().load)
        await next.start()
        #expect(next.active == .cohereNano)
        #expect(await remove(after: next) == .init(removed: 2, complete: true))
        #expect(!old.contains(where: exists))
    }

    @Test("Other saved choices stay", arguments: ["parakeet-ultra", "parakeet-multilingual", "tinyasr", "cohere-nano"])
    func others(saved: String) async {
        defaults.set(saved, forKey: SpeechModels.key)
        defaults.set("ja", forKey: "cohereNanoLanguage")
        let models = SpeechModels(
            defaults: defaults,
            ultraInstalled: {
                Issue.record("looked for Ultra")
                return true
            }, loader: loader.load)
        await models.start()
        #expect(models.activeID == saved && models.cohereLanguage == .japanese)
        #expect(defaults.string(forKey: SpeechModels.key) == saved)
    }

    @Test("A model picked while Morse looks for Ultra wins")
    func pickedMeanwhile() async {
        defaults.set("parakeet-clean", forKey: SpeechModels.key)
        let (looking, look) = AsyncStream<Void>.makeStream()
        let found = DispatchSemaphore(value: 0)
        let models = SpeechModels(
            defaults: defaults,
            ultraInstalled: {
                look.yield()
                found.wait()
                return true
            }, loader: loader.load)
        let start = Task { await models.start() }
        for await _ in looking { break }
        await models.choose(.tinyASR)
        found.signal()
        await start.value
        #expect(models.active == .tinyASR && models.chosen == .tinyASR)
    }

    @Test("Both downloads go once, with their folders, and nothing beside them")
    func removesOnce() async throws {
        let old = try download()
        let ultra = try folder.write("Models/parakeet-ultra/parakeet_vocab.json")
        #expect(old.count == 40)
        #expect(await removeOld() == .init(removed: 2, complete: true))
        #expect(Leftovers.parakeetFolders.allSatisfy { !exists(cache.appending(path: $0)) })
        #expect(exists(ultra))
        let again = try download()
        #expect(await removeOld() == .init())
        #expect(again.allSatisfy(exists))
    }

    @Test("An interrupted download's partial files go too, but not another file's")
    func partialDownload() async throws {
        let weights = "Models/bark-3.0-clean/Encoder.mlmodelc/weights/weight.bin"
        try folder.write("Models/bark-3.0-clean/.fluidaudio-revision", Leftovers.parakeetRevision)
        try folder.write(weights + ".partial", "x")
        try folder.write(weights + ".partial.etag", "x")
        try download(only: "bark-3.0")
        let other = try folder.write("Models/bark-3.0/Encoder_lut3.mlmodelc/weights/weight.bin.partial", "x")
        #expect(await removeOld() == .init(removed: 2, complete: true))
        #expect(!exists(cache.appending(path: "bark-3.0-clean")))
        #expect(exists(other))
    }

    @Test("Retry after a failed load loads the picked model, and isn't offered while one loads or runs")
    func retry() async {
        defaults.set("parakeet-clean", forKey: SpeechModels.key)
        await loader.fail(.cohereNano)
        let models = models(ultra: false)
        await models.start()
        #expect(models.needsLoad(.cohereNano))
        await loader.recover(.cohereNano)
        await loader.hold(.cohereNano)
        let retry = Task { await models.choose(.cohereNano) }
        await loader.waitUntilStarted(.cohereNano)
        #expect(!models.needsLoad(.cohereNano))
        await loader.release(.cohereNano)
        await retry.value
        #expect(models.active == .cohereNano && models.failure == nil && !models.needsLoad(.cohereNano))
    }

    @Test("Files Morse never listed stay, with the folder's revision marker")
    func keepsUnlisted() async throws {
        try download()
        let other = try folder.write("Models/bark-3.0/Encoder_lut3.mlmodelc/model.mil")
        let beside = try folder.write("Models/bark-3.0/Encoder.mlmodelc/metadata.json")
        #expect(await removeOld().complete)
        #expect(exists(other) && exists(beside))
        #expect(exists(cache.appending(path: "bark-3.0/.fluidaudio-revision")))
        #expect(!exists(cache.appending(path: "bark-3.0/Encoder.mlmodelc/model.mil")))
        #expect(!exists(cache.appending(path: "bark-3.0-clean")))
    }

    @Test("A folder at another commit, or with no commit marked, stays", arguments: ["other", nil])
    func otherRevision(revision: String?) async throws {
        let old = try download(revision: revision)
        #expect(await removeOld() == .init())
        #expect(old.allSatisfy(exists))
    }

    @Test("Links are never followed: a linked folder, file or cache stays, and so does what it points to")
    func links() async throws {
        let files = FileManager.default
        let old = try download()
        let elsewhere = folder.url.appending(path: "Elsewhere")
        try files.moveItem(at: cache.appending(path: "bark-3.0"), to: elsewhere)
        try files.createSymbolicLink(at: cache.appending(path: "bark-3.0"), withDestinationURL: elsewhere)
        let vocabulary = cache.appending(path: "bark-3.0-clean/parakeet_vocab.json")
        let shared = try folder.write("shared.json")
        try files.removeItem(at: vocabulary)
        try files.createSymbolicLink(at: vocabulary, withDestinationURL: shared)
        #expect(await removeOld() == .init(removed: 0, complete: false))
        #expect(old.allSatisfy(exists) && exists(shared))

        let linked = folder.url.appending(path: "Linked")
        try files.createSymbolicLink(at: linked, withDestinationURL: cache)
        #expect(await Leftovers.removeOldParakeet(active: .ultra, defaults: defaults, models: linked).removed == 0)
        #expect(old.allSatisfy(exists))
    }

    private func removeOld() async -> Leftovers.Outcome {
        await Leftovers.removeOldParakeet(active: .cohereNano, defaults: defaults, models: cache)
    }

    private func remove(after models: SpeechModels) async -> Leftovers.Outcome {
        await Leftovers.removeOldParakeet(active: models.active, defaults: defaults, models: cache)
    }

    /// Both models as Morse left them, with small stand-ins for the files.
    @discardableResult
    private func download(
        only names: String..., revision: String? = Leftovers.parakeetRevision
    ) throws -> [URL] {
        try (names.isEmpty ? Leftovers.parakeetFolders : names).flatMap { name in
            if let revision { try folder.write("Models/\(name)/.fluidaudio-revision", revision + "\n") }
            return try Leftovers.parakeetFiles.map { try folder.write("Models/\(name)/\($0)", "x") }
        }
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
}
