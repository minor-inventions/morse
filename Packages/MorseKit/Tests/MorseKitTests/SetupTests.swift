import Foundation
import Testing

@testable import MorseDictation
@testable import MorseShell
@testable import MorseSpeech

@Suite("First launch: the setup screen")
struct SetupTests {
    @MainActor @Test(arguments: [true, false])
    func firstSentence(interrupted: Bool) async throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        if interrupted {
            let loader = FakeLoader()
            await loader.fail(.standard)
            let first = SpeechModels(defaults: defaults, loader: loader.load)
            await first.start()
            #expect(first.engine == nil && first.failure != nil)
            var setup = Setup()
            setup.request(.microphone)
            setup.refresh(mic: .denied, accessibility: true, screen: false)
            #expect(setup.nextPermission == .microphone)
            setup.saveOnQuit(in: defaults)
        }

        var setup = Setup.resume(in: defaults) ?? Setup()
        if interrupted {
            setup.refresh(mic: .denied, accessibility: true, screen: false)
            #expect(setup.nextPermission == .microphone)
            setup.request(.microphone)
        }
        setup.refresh(mic: .allowed, accessibility: true, screen: false)
        #expect(setup.nextPermission == .practice)
        let models = SpeechModels(defaults: defaults) { _, _ in FixedSpeech(text: "See you tomorrow.") }
        await models.start()
        #expect(models.active == .standard && models.failure == nil)
        let engine = try #require(models.engine)
        let result = try await Pipeline(speech: engine).run(testTone, context: Context(), mode: .dictate)
        #expect(result.outcome == .paste("See you tomorrow."))
    }

    @Test(
        "Opens at launch only for someone new, and only once",
        arguments: [(false, false, true), (true, false, false), (false, true, false), (true, true, false)])
    func opensAtLaunch(hasDictated: Bool, shown: Bool, opens: Bool) {
        #expect(Setup.opensAtLaunch(hasDictated: hasDictated, shown: shown) == opens)
    }

    @Test("A permission restart resumes once and follows the current grants")
    func resume() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(!Setup.takeResume(in: defaults))
        Setup.requestResume(in: defaults)
        #expect(Setup.takeResume(in: defaults))
        #expect(!Setup.takeResume(in: defaults))
        #expect(Setup(mic: .allowed, accessibility: true).nextPermission == .practice)
        #expect(Setup(mic: .allowed, accessibility: false).nextPermission == .accessibility)
        #expect(Setup(mic: .denied, accessibility: true).nextPermission == .microphone)
    }

    @Test("Practice uses the active shortcut and waits for speech recognition")
    func practice() {
        #expect(Setup.tryIt(tap: "⌥Space", hold: "⌥Space", download: .preparing) == "Preparing the speech model")
        #expect(Setup.tryIt(tap: "F5", hold: "F6", download: nil) == "Tap F5 and say a few words. Tap again to finish.")
        #expect(Setup.tryIt(tap: "F5", hold: nil, download: nil) == "Tap F5 and say a few words. Tap again to finish.")
        #expect(Setup.tryIt(tap: nil, hold: "F6", download: nil) == "Hold F6 and say a few words. Release to finish.")
        #expect(Setup.tryIt(tap: nil, hold: nil, download: nil) == "Choose your dictation shortcut.")
        #expect(Setup.listening(tap: "F5", handsFree: true) == "Tap F5 again to finish.")
        #expect(Setup.listening(tap: "F5", handsFree: false) == "Release your shortcut to finish.")
        #expect(Setup.listening(tap: nil, handsFree: true) == "Click the pill to finish.")
    }
}
