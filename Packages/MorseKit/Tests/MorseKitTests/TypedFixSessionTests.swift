import Foundation
import MorseDictation
import MorseSpeech
import Testing

@testable import MorseShell

@MainActor
@Suite struct TypedFixSessionTests {
    private let fixture = ProviderFixture()
    private let folder = TestFolder()

    private func session() -> DictationSession {
        DictationSession(
            audio: DispatchQueue(label: "test"),
            speechModels: SpeechModels(defaults: fixture.defaults) { _, _ in FixedSpeech(text: "") },
            providers: fixture.providers, words: UserWords(folder: folder.url))
    }

    @Test("A spelling typed over a paste is offered once it stands still, and never over another offer")
    func typedFix() async throws {
        let session = session()
        let host = TestDictationHost()
        session.host = host
        var looks = ["Ask Sara now", "Ask Sar now", "Ask Sarah now", "Ask Sarah now"]
        session.watchForTypedFix(in: "Ask Sara now", every: .milliseconds(1)) { looks.removeFirst() }
        await session.typedFix?.value
        #expect(host.suggestedSpelling?.written == "Sarah")
        #expect(looks.isEmpty)

        session.watchForTypedFix(in: "Ask Sara now", every: .milliseconds(1)) {
            Issue.record("Looked with an offer open")
            return nil
        }
        await session.typedFix?.value

        host.suggestedSpelling = nil
        session.watchForTypedFix(in: "Ask Sara now", every: .seconds(60)) { "Ask Sarah now" }
        let watching = session.typedFix
        session.forgetPrevious()
        await watching?.value
        #expect(host.suggestedSpelling == nil)
    }
}
