@preconcurrency import FluidAudio
import Foundation
import MorseCore
import MorseText
import Testing

@testable import MorseShell
@testable import MorseSpeech

@Suite struct SpeechModelCatalogTests {
    @Test("Every listed model has an engine that can load it")
    func everyModelIsLoadable() {
        #expect(Set(SpeechModel.all.map(\.id)).count == SpeechModel.all.count)
        for model in SpeechModel.all {
            switch model.engine {
            case .transcribeCpp: #expect(model == .unified, "\(model.name)")
            case .tinyASR: #expect(model == .tinyASR)
            case .parakeet: #expect(ParakeetSpeech.supports(model), "\(model.name)")
            case .cohere: #expect(model == .cohereNano, "\(model.name)")
            }
        }
        #expect(!ParakeetSpeech.supports(.cohereNano))
    }

    @Test("Parakeet Ultra follows English number rules in English, and keeps its digits in Multilingual")
    func ultraStyle() {
        #expect(UltraMode.english.style.rules.map(\.id) == TextRules.cohere.rules.map(\.id) + ["ultra-hyphens"])
        #expect(UltraMode.multilingual.style.rules.isEmpty)
    }

    @Test("Parakeet Unified is the default, listed first, and writes by Ultra's English rules")
    func unified() {
        #expect(SpeechModel.standard == .unified)
        #expect(SpeechModel.all.first == .unified)
        #expect(SpeechModel(id: "parakeet-unified") == .unified)
        #expect(PinnedModel.own.contains(.unified))
        #expect(PinnedModel.unified.files.keys.sorted() == [PinnedModel.unifiedFile])
    }

    @Test func findsAModelBySavedID() {
        #expect(SpeechModel(id: "parakeet-verbatim") == .verbatim)
        #expect(SpeechModel(id: "cohere-nano") == .cohereNano)
        #expect(SpeechModel(id: "parakeet-multilingual") == .ultra)
        #expect(SpeechModel(id: "no-such-model") == nil)
        #expect(SpeechModel.savedIDs.allSatisfy { SpeechModel(id: $0) != nil })
    }
}

@MainActor
@Suite struct SpeechModelSwitchingTests {
    let defaults = UserDefaults(suiteName: "morse-tests-\(UUID().uuidString)")!
    let loader = FakeLoader()

    /// Someone dictating with Parakeet Clean already.
    init() { defaults.set(SpeechModel.clean.id, forKey: SpeechModels.key) }

    func makeModels() -> SpeechModels {
        SpeechModels(defaults: defaults, loader: loader.load)
    }

    @Test("First launch loads Parakeet Unified")
    func startsWithTheStandardModel() async {
        defaults.removeObject(forKey: SpeechModels.key)
        let models = makeModels()
        await models.start()
        #expect(models.engine?.name == "Parakeet Unified")
        #expect(models.active == .unified)
        #expect(models.loading == nil)
        await models.moveFromClean()
        #expect(models.active == .unified)
    }

    @Test("The choice survives a restart")
    func remembersTheChoice() async {
        let first = makeModels()
        await first.start()
        await first.choose(.verbatim)

        let second = makeModels()
        #expect(second.chosen == .verbatim)
        await second.start()
        #expect(second.engine?.name == "Parakeet Verbatim")
    }

    @Test("A saved model that's no longer listed falls back to the default")
    func unknownSavedChoice() {
        defaults.set("parakeet-retired", forKey: SpeechModels.key)
        #expect(makeModels().chosen == .unified)
    }

    @Test("While a new model downloads, dictation keeps the old one, then switches")
    func keepsOldEngineWhileLoading() async throws {
        let models = makeModels()
        await models.start()
        await loader.hold(.verbatim)

        let switching = Task { await models.choose(.verbatim) }
        await loader.waitUntilStarted(.verbatim)

        #expect(models.chosen == .verbatim)
        #expect(models.engine?.name == "Parakeet Clean")
        #expect(models.loading == .init(model: .verbatim, progress: 0.5, stage: .downloading))

        await loader.release(.verbatim)
        await switching.value
        #expect(models.engine?.name == "Parakeet Verbatim")
        #expect(models.active == .verbatim)
        #expect(models.loading == nil)
    }

    @Test func optionalTinyASR() async {
        let models = SpeechModels(defaults: defaults) { model, _ in
            FixedSpeech(name: model.name, text: model.name)
        }
        await models.start()
        #expect(models.active == .clean)
        await models.choose(.tinyASR)
        #expect(models.active == .tinyASR)
        #expect(models.engine?.name == "TinyASR")
        #expect(makeModels().chosen == .tinyASR)
        await models.choose(.clean)
        #expect(models.active == .clean)
    }

    @Test("Switching engines mid-dictation: the dictation finishes on the old one, which is then let go")
    func switchesEnginesMidDictation() async throws {
        var parakeet = HeldEngine(name: "Parakeet Clean")
        weak let released = parakeet
        // Handed over once and forgotten, so only SpeechModels and the dictation hold it.
        let first = Handover(parakeet)
        let models = SpeechModels(defaults: defaults) { model, _ in
            if model.engine == .parakeet, let engine = await first.take() { return engine }
            return FixedSpeech(name: model.name, text: model.name)
        }
        await models.start()
        let engine = try #require(models.engine)

        // A dictation is transcribing on Parakeet when the user picks Cohere Nano.
        let dictation = Task { try await engine.transcribe([0.1]) }
        await parakeet.waitUntilTranscribing()
        await models.choose(.cohereNano)
        #expect(models.active == .cohereNano)
        #expect(models.engine?.name == "Cohere Nano")

        await parakeet.finish()
        #expect(try await dictation.value == "Parakeet Clean")
        #expect(try await models.engine?.transcribe([0.1]) == "Cohere Nano")

        // Nothing holds the old engine once its dictation is done: its memory goes.
        _ = consume engine
        parakeet = HeldEngine(name: "another")
        #expect(released == nil)

        // And back again.
        await models.choose(.clean)
        #expect(models.engine?.name == "Parakeet Clean")
    }

    @Test("Picking another model mid-download: the last pick wins")
    func lastChoiceWins() async {
        let models = makeModels()
        await models.start()
        await loader.hold(.verbatim)

        let slow = Task { await models.choose(.verbatim) }
        await loader.waitUntilStarted(.verbatim)
        await models.choose(.ultra)
        #expect(models.engine?.name == "Parakeet Ultra")

        await loader.release(.verbatim)
        await slow.value
        #expect(models.engine?.name == "Parakeet Ultra")
        #expect(models.chosen == .ultra)
        #expect(models.loading == nil)
    }

    @Test("Going back to the model in use cancels the download")
    func backToActiveCancelsDownload() async {
        let models = makeModels()
        await models.start()
        await loader.hold(.verbatim)

        let slow = Task { await models.choose(.verbatim) }
        await loader.waitUntilStarted(.verbatim)
        await models.choose(.clean)
        #expect(models.loading == nil)
        #expect(models.chosen == .clean)

        await loader.release(.verbatim)
        await slow.value
        #expect(models.engine?.name == "Parakeet Clean")
        #expect(SpeechModels(defaults: defaults, loader: loader.load).chosen == .clean)
    }

    @Test("Picking another model while the first is still loading: launch ends ready with the new one")
    func pickDuringLaunch() async throws {
        let models = makeModels()
        await loader.hold(.clean)
        await loader.hold(.verbatim)
        let launching = Task { () -> String? in
            await models.start()
            return models.engine?.name
        }
        await loader.waitUntilStarted(.clean)

        let picking = Task { await models.choose(.verbatim) }
        await loader.waitUntilStarted(.verbatim)
        await loader.release(.clean)
        // timing-ok: absence check, can't fail falsely (a premature return from start() would happen here)
        try await Task.sleep(for: .milliseconds(50))
        await loader.release(.verbatim)

        #expect(await launching.value == "Parakeet Verbatim")
        await picking.value
    }

    @Test("A failed download keeps the old model and says why")
    func failedDownloadKeepsOldModel() async {
        let models = makeModels()
        await models.start()
        await loader.fail(.ultra)

        await models.choose(.ultra)
        #expect(models.engine?.name == "Parakeet Clean")
        #expect(models.chosen == .clean)
        #expect(models.loading == nil)
        #expect(models.failure != nil)

        await models.choose(.verbatim)
        #expect(models.failure == nil)
    }

    @Test("A download that didn't match Morse's hashes is told apart, and says so plainly")
    func downloadDidntMatch() async {
        let models = makeModels()
        var results: [SpeechModels.LoadResult] = []
        models.onLoad = { _ in { results.append($0) } }
        await models.start()
        await loader.fail(.verbatim)
        await models.choose(.verbatim)
        #expect(!models.failedCheck)

        await loader.failCheck(.ultra)
        await models.choose(.ultra)
        #expect(models.failedCheck)
        #expect(results.suffix(2) == [.failed, .mismatch])
        #expect(models.engine?.name == "Parakeet Clean")
        #expect(
            models.failure
                == "Couldn't load Parakeet Ultra: The Parakeet Ultra download didn't match the copy Morse expects, so it wasn't used."
        )
    }
}

@MainActor
@Suite struct LoadingStageTests {
    let defaults = UserDefaults(suiteName: "morse-tests-\(UUID().uuidString)")!
    let loader = FakeLoader()

    /// Starts loading Clean with `steps` reported, and returns what `loading` says
    /// once they're all in.
    func stage(after steps: [LoadStep]) async -> SpeechModels.Loading? {
        await loader.report(steps)
        await loader.hold(.clean)
        defaults.set(SpeechModel.clean.id, forKey: SpeechModels.key)
        // Its own clock, never moved: a slow test machine can't turn opening into preparing.
        let models = SpeechModels(defaults: defaults, sleeper: ManualClock(), loader: loader.load)
        let start = Task { await models.start() }
        await loader.waitUntilStarted(.clean)
        let seen = models.loading
        await loader.release(.clean)
        await start.value
        return seen
    }

    @Test(
        "Opening cached files, downloading, and preparing after a download",
        arguments: [
            (false, false, SpeechModels.Loading.Stage.opening),
            (true, true, .downloading),
            (true, false, .preparing),
        ])
    func stages(first: Bool, last: Bool, expected: SpeechModels.Loading.Stage) async {
        let seen = await stage(after: [
            .init(fraction: 0.4, downloading: first), .init(fraction: 0.8, downloading: last),
        ])
        #expect(seen == .init(model: .clean, progress: 0.8, stage: expected))
    }

    @Test("Getting the speech model ready before the word checker downloads still counts as downloading")
    func betweenDownloads() async {
        let seen = await stage(after: [
            .init(fraction: 0.4, downloading: true, last: false), .init(fraction: 0.7, downloading: false, last: false),
        ])
        #expect(seen?.stage == .downloading)
    }

    @Test("Downloading, then preparing, never back: the word checker downloads before the end")
    func bothDownloads() async {
        let seen = await stage(after: [
            .init(fraction: 0.4, downloading: true, last: false), .init(fraction: 0.7, downloading: false, last: false),
            .init(fraction: 0.85, downloading: true), .init(fraction: 0.95, downloading: false),
        ])
        #expect(seen == .init(model: .clean, progress: 0.95, stage: .preparing))
    }

    @Test("A step that arrives late doesn't move progress back or undo preparing")
    func outOfOrder() async {
        let seen = await stage(after: [
            .init(fraction: 0.4, downloading: true), .init(fraction: 0.8, downloading: false),
            .init(fraction: 0.39, downloading: true),
        ])
        #expect(seen == .init(model: .clean, progress: 0.8, stage: .preparing))
    }
}

/// Stands in for the model download: reports half-way progress (or `steps`), can
/// be held at that point until the test releases it, or made to fail.
actor FakeLoader {
    private var steps = [LoadStep(fraction: 0.5, downloading: true)]
    func report(_ steps: [LoadStep]) { self.steps = steps }
    struct Failed: Error {}
    private var held: [String: CheckedContinuation<Void, Never>] = [:]
    private var holding: Set<String> = []
    private var failing: Set<String> = []
    private var mismatched: Set<String> = []
    private var started: Set<String> = []
    private var startWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    func hold(_ model: SpeechModel) { holding.insert(model.id) }
    func fail(_ model: SpeechModel) { failing.insert(model.id) }
    func failCheck(_ model: SpeechModel) { mismatched.insert(model.id) }

    func release(_ model: SpeechModel) {
        holding.remove(model.id)
        held.removeValue(forKey: model.id)?.resume()
    }

    func waitUntilStarted(_ model: SpeechModel) async {
        if started.contains(model.id) { return }
        await withCheckedContinuation { startWaiters[model.id, default: []].append($0) }
    }

    nonisolated func load(
        _ model: SpeechModel, progress: @escaping @MainActor @Sendable (LoadStep) -> Void
    ) async throws -> any SpeechToText {
        for step in await steps { await progress(step) }
        try await run(model)
        return FixedSpeech(name: model.name, text: model.name)
    }

    private func run(_ model: SpeechModel) async throws {
        if failing.contains(model.id) { throw Failed() }
        if mismatched.contains(model.id) {
            throw ModelDidntMatch(model: model.name, files: ["vocab.json"])
        }
        if holding.contains(model.id) {
            await withCheckedContinuation { continuation in
                held[model.id] = continuation
                markStarted(model)
            }
        } else {
            markStarted(model)
        }
    }

    private func markStarted(_ model: SpeechModel) {
        started.insert(model.id)
        for waiter in startWaiters.removeValue(forKey: model.id) ?? [] { waiter.resume() }
    }
}

@Suite struct PillDownloadFromLoadingTests {
    let model = SpeechModel.clean

    @Test("The pill shows a download only while files arrive or the model is made ready")
    func stages() {
        #expect(Pill.Download(loading: nil) == nil)
        #expect(Pill.Download(loading: .init(model: model, progress: 0.2, stage: .opening)) == nil)
        #expect(Pill.Download(loading: .init(model: model, progress: 0.4, stage: .downloading)) == .downloading(0.4))
        #expect(Pill.Download(loading: .init(model: model, progress: 0.9, stage: .preparing)) == .preparing)
    }
}
