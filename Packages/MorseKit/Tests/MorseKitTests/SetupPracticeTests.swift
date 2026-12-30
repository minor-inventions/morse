import MorseKeys
import MorseSpeech
import Testing

@testable import MorseDictation
@testable import MorseModels
@testable import MorseShell

@MainActor @Suite struct SetupPracticeTests {
    @Test func practiceHoldNeverLatchesOrStopsAnotherTake() {
        var trigger = Trigger(.oneKey(lone: true))
        #expect(trigger.handle(.practiceDown, at: 0) == [.listen])
        #expect(trigger.isListening && !trigger.isHandsFree)
        #expect(trigger.handle(.practiceUp, at: 0.01) == [.finish])
        #expect(trigger.state == .idle)
        #expect(trigger.handle(.practiceDown, at: 1) == [.listen])
        #expect(trigger.handle(.escape, at: 2) == [.discard])
        #expect(trigger.handle(.click, at: 3) == [.listen])
        #expect(trigger.handle(.practiceUp, at: 4).isEmpty)
        #expect(trigger.isHandsFree)
    }

    @Test func meetingRehearsalEndsOnlyAfterNotes() {
        var step = Setup.MeetingStep.preference
        #expect(step.back == nil)
        for expected in [Setup.MeetingStep.consent, .practice, .recording, .notes] {
            #expect(step.next == expected)
            #expect(expected.back == step)
            step = expected
        }
        #expect(step.next == nil)
    }

    @Test func grants() {
        for mic in [Setup.Mic.notAsked, .denied, .allowed] {
            for paste in [true, false] {
                let step = Setup(mic: mic, accessibility: paste).nextPermission
                #expect(step == (mic == .allowed ? (paste ? .practice : .accessibility) : .microphone))
            }
        }
    }

    @Test func practiceDoesNotAssignOrChangeCredentials() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        let choice = try #require(settings.options(.api(.openAI), for: .cleanup).first)
        let revision = settings.credentialRevision
        let engine = try #require(settings.practiceEngine(choice, revision: revision))
        #expect(!(engine is Unavailable))
        #expect(!settings.cleanup.enabled)
        #expect(fixture.reopen().cleanup.source == nil)
        try settings.saveKey("other", for: .api(.openAI))
        #expect(settings.practiceEngine(choice, revision: revision) == nil)
    }

    @Test func localPracticeUsesOnlySelectedModel() async throws {
        let fixture = ProviderFixture()
        let settings = ProviderSettings(
            defaults: fixture.defaults, keys: fixture.keys,
            localText: LocalTextTests.Engine(isInstalled: true))
        let answer = try await settings.polishPractice(
            "um move it", choice: .localCleanup(.downloaded), revision: settings.credentialRevision)
        #expect(answer == "Move it.")
        #expect(!settings.cleanup.enabled)
        #expect(fixture.reopen().cleanup.source == nil)
    }

    @Test func protectsMeaning() throws {
        let original = "don't call before 7"
        #expect(try Pipeline.practiceReply("Don’t call before 7.", for: original) == "Don’t call before 7.")
        #expect(throws: CleanupError.self) { try Pipeline.practiceReply("call before 7", for: original) }
        #expect(throws: CleanupError.self) { try Pipeline.practiceReply("don't call before 9", for: original) }
        #expect(throws: CleanupError.self) { try Pipeline.practiceReply("", for: original) }
    }
}
