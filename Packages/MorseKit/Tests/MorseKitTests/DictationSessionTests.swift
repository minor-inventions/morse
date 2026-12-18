import Foundation
import MorseContext
import MorseDictation
import MorseModels
import MorseSpeech
import Testing

@testable import MorseShell

@MainActor
@Suite struct DictationSessionTests {
    private let fixture = ProviderFixture()
    private let folder = TestFolder()

    private func session() -> DictationSession {
        let models = SpeechModels(defaults: fixture.defaults) { _, _ in FixedSpeech(text: "") }
        let providers = fixture.providers
        providers.cleanup.enabled = true
        providers.cleanup.provider = .anthropic
        providers.cleanup.model = CleanupModel.claudeHaiku.id
        return DictationSession(
            audio: DispatchQueue(label: "test"), speechModels: models, providers: providers,
            words: UserWords(folder: folder.url))
    }

    @Test("Replacing a credential after release withholds the transcript even at the same destination")
    func credential() throws {
        let session = session()
        let take = DictationSession.ReleasedTake(session)
        #expect(take.maySend(session.cleanup))
        try fixture.providers.saveKey("test-key", for: .api(.anthropic))
        #expect(take.sameDestination(session.cleanup))
        #expect(!take.maySend(session.cleanup))
        #expect(take.withheldCleanup)
    }

    @Test("An assistant reply keeps its draft destination and skips cleanup after the card closes")
    func reply() {
        let session = session()
        session.chatTake = Chat.Draft().recording(during: UUID())
        let take = DictationSession.ReleasedTake(session)
        session.chatTake = nil
        #expect(take.chat?.skipsCleanup == true)
        #expect(session.cleanupForTake(take) == nil)
    }

    @Test("A password discovered after release still blocks cleanup for that take")
    func password() {
        let session = session()
        let take = DictationSession.ReleasedTake(session)
        _ = session.privacy.check(current: nil, passwordField: true, secureInput: { _ in false })
        session.privacy = TakePrivacy(front: nil)
        #expect(session.cleanupForTake(take) == nil)
        #expect(take.withheldCleanup)
    }
}
