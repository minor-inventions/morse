import Foundation
import Testing

@testable import MorseShell
@testable import MorseSpeech

/// Which speech model writes up a meeting.
@MainActor
@Suite struct MeetingSpeechTests {
    let defaults = UserDefaults(suiteName: "MeetingSpeechTests-\(UUID().uuidString)")!

    func models(_ picked: SpeechModel) async -> SpeechModels {
        defaults.set(picked.id, forKey: SpeechModels.key)
        let models = SpeechModels(defaults: defaults) { model, _ in FixedSpeech(name: model.name, text: "") }
        await models.start()
        return models
    }

    @Test(arguments: [SpeechModel.clean, .verbatim, .tinyASR]) func ultraStandsInForAModelThatIsBadAtMeetings(
        picked: SpeechModel
    ) async throws {
        let models = await models(picked)
        let engine = try await models.forMeeting(ultraReady: true) { FixedSpeech(name: "meeting " + $0.id, text: "") }
        #expect(engine.name == "meeting parakeet-multilingual")
        #expect(models.active == picked, "dictation keeps its own")
    }

    @Test(arguments: [SpeechModel.cohereNano, .ultra, .multilingual]) func aGoodDictationModelIsNotLoadedTwice(
        picked: SpeechModel
    ) async throws {
        let engine = try await models(picked).forMeeting(ultraReady: true) { _ in
            Issue.record("loaded another model")
            throw CancellationError()
        }
        #expect(engine.name == picked.name)
    }

    @Test func withoutUltraDictationsModelWritesIt() async throws {
        let engine = try await models(.clean).forMeeting(ultraReady: false) { _ in
            Issue.record("downloaded without asking")
            throw CancellationError()
        }
        #expect(engine.name == SpeechModel.clean.name)
    }

    @Test func aMeetingIsStillWrittenWhenUltraWontLoad() async throws {
        var failed = false
        let engine = try await models(.clean).forMeeting(
            ultraReady: true, load: { _ in throw CocoaError(.fileReadUnknown) }, ultraFailed: { failed = true })
        #expect(engine.name == SpeechModel.clean.name)
        #expect(failed)
    }

    @Test func aMissingUltraIsNeverDownloaded() async {
        let cache = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        await #expect(throws: ParakeetSpeech.NotInstalled.self) {
            _ = try await ParakeetSpeech.loadInstalled(.multilingual, cache: cache.appending(path: "ultra"))
        }
        #expect(!FileManager.default.fileExists(atPath: cache.path))
    }

    @Test func nothingLoadedThrows() async {
        let models = SpeechModels(defaults: defaults) { _, _ in throw CancellationError() }
        await #expect(throws: SpeechModels.NothingLoaded.self) {
            _ = try await models.forMeeting(ultraReady: false)
        }
    }
}
