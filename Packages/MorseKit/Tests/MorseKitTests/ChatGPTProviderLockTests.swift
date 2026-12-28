import Foundation
import Testing

@testable import MorseChatGPT
@testable import MorseModels

@MainActor
struct ChatGPTProviderLockTests {
    @Test("Provider settings preserve the shared renewal lock through the credentials wrapper")
    func wrappedStores() {
        let fixture = ProviderFixture()
        let app = ProviderSettings(
            defaults: fixture.defaults, keys: Keychain(service: "morse-tests-\(UUID())"),
            http: ProviderTestHTTP { _ in throw URLError(.badURL) })
        #expect(app.assistant.providers.chatGPT.renewal?.folder == ChatGPTRenewalLock.standard.folder)
        #expect(fixture.providers.assistant.providers.chatGPT.renewal == nil)
    }
}
