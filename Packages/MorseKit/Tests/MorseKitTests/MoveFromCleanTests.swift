import Foundation
import Testing

@testable import MorseSpeech

/// Parakeet Clean was the default, and Morse saves the default as if it had been picked.
@MainActor
@Suite struct MoveFromCleanTests {
    let defaults = UserDefaults(suiteName: "morse-tests-\(UUID().uuidString)")!
    let loader = FakeLoader()

    /// A launch, with Clean loaded and the move not yet begun.
    func launch() async -> SpeechModels {
        let models = SpeechModels(defaults: defaults, loader: loader.load)
        await models.start()
        return models
    }

    init() { defaults.set(SpeechModel.clean.id, forKey: SpeechModels.key) }

    @Test("Clean keeps dictating until the new default is ready, and quitting halfway starts on Clean again")
    func moves() async {
        let models = await launch()
        await loader.hold(.cohereNano)
        let moving = Task { await models.moveFromClean { false } }
        await loader.waitUntilStarted(.cohereNano)
        #expect(models.engine?.name == "Parakeet Clean")
        #expect(models.chosen == .clean)
        // Not a whole launch: if the choice had been saved, it would wait for the held download.
        #expect(SpeechModels(defaults: defaults, loader: loader.load).chosen == .clean)

        await loader.release(.cohereNano)
        await moving.value
        #expect(models.engine?.name == "Cohere Nano")
        #expect(models.chosen == .cohereNano)
        #expect(await launch().active == .cohereNano)
    }

    @Test("The move listens for English, whatever was picked while trying Nano before")
    func listensForEnglish() async {
        defaults.set(SpokenLanguage.japanese.rawValue, forKey: "cohereNanoLanguage")
        let models = await launch()
        await models.moveFromClean { false }
        #expect(models.active == .cohereNano && models.cohereLanguage == .english)
        #expect(await launch().cohereLanguage == .english)
    }

    @Test("Someone whose meetings Ultra writes up in other languages stays")
    func multilingualMeetings() async {
        let models = await launch()
        await models.moveFromClean { true }
        #expect(models.active == .clean && models.chosen == .clean)
    }

    @Test("Someone who gets Ultra while Nano is on its way stays, and keeps Nano's language")
    func ultraMeanwhile() async {
        defaults.set(SpokenLanguage.japanese.rawValue, forKey: "cohereNanoLanguage")
        let models = await launch()
        var asked = 0
        await models.moveFromClean {
            asked += 1
            return asked > 1
        }
        #expect(asked == 2)
        #expect(models.active == .clean && models.chosen == .clean && models.loading == nil && !models.moving)
        #expect(models.cohereLanguage == .japanese)
        #expect(await launch().active == .clean)
    }

    @Test("Someone who picks Clean again afterwards keeps it")
    func pickedAgain() async {
        let models = await launch()
        await models.moveFromClean { false }
        await models.choose(.clean)
        let next = await launch()
        await next.moveFromClean { false }
        #expect(next.active == .clean && next.chosen == .clean)
    }

    @Test("Someone who came to Clean from another model keeps it")
    func pickedFromAnother() async {
        defaults.set(SpeechModel.verbatim.id, forKey: SpeechModels.key)
        let models = await launch()
        await models.moveFromClean { false }
        #expect(models.active == .verbatim)
        await models.choose(.clean)
        await models.moveFromClean { false }
        #expect(models.active == .clean)
    }

    @Test("Picking a model stops the move for good, also Clean itself", arguments: [SpeechModel.clean, .verbatim])
    func pickedMeanwhile(_ pick: SpeechModel) async {
        let models = await launch()
        await loader.hold(.cohereNano)
        let moving = Task { await models.moveFromClean { false } }
        await loader.waitUntilStarted(.cohereNano)
        await models.choose(pick)
        await loader.release(.cohereNano)
        await moving.value
        #expect(models.active == pick && models.chosen == pick && models.loading == nil)
        let next = await launch()
        await next.moveFromClean { false }
        #expect(next.active == pick)
    }

    @Test("Picking the new model while it's on its way makes it the user's")
    func pickedOnItsWay() async {
        let models = await launch()
        await loader.hold(.cohereNano)
        let moving = Task { await models.moveFromClean { false } }
        await loader.waitUntilStarted(.cohereNano)
        await models.choose(.cohereNano)
        #expect(models.chosen == .cohereNano && models.active == .clean)
        await loader.release(.cohereNano)
        await moving.value
        #expect(models.active == .cohereNano)
    }

    @Test("A failed download stays on Clean and says nothing, for three launches", arguments: [false, true])
    func fails(mismatch: Bool) async {
        if mismatch { await loader.failCheck(.cohereNano) } else { await loader.fail(.cohereNano) }
        for _ in 1...SpeechModels.moveTries {
            let models = await launch()
            var results: [SpeechModels.LoadResult] = []
            models.onLoad = { _ in { results.append($0) } }
            await models.moveFromClean { false }
            #expect(models.engine?.name == "Parakeet Clean")
            #expect(models.chosen == .clean && models.loading == nil)
            #expect(models.failure == nil && !models.failedCheck)
            #expect(results == [mismatch ? .mismatch : .failed])
        }
        let models = await launch()
        models.onLoad = { _ in
            Issue.record("tried again")
            return { _ in }
        }
        await models.moveFromClean { false }
        #expect(models.active == .clean)
    }

    @Test("A failed try is made again at the next launch")
    func triesAgain() async {
        await loader.fail(.cohereNano)
        await launch().moveFromClean { false }
        let working = SpeechModels(defaults: defaults, loader: FakeLoader().load)
        await working.start()
        await working.moveFromClean { false }
        #expect(working.active == .cohereNano)
    }
}
