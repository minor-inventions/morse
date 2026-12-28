import Foundation
import Synchronization
import Testing

@testable import MorseChatGPT
@testable import MorseModels

/// The first read starts renewal. The locked read sees another copy's update.
private final class UpdatedAccountKeys: KeyStore {
    private let initial: Mutex<String?>
    private let updated: @Sendable () throws -> String

    init(block: String?, permitted: Bool) throws {
        @Sendable func record(expires: TimeInterval, earliest: Date?, scopes: [String], block: String?) throws -> String
        {
            struct Saved: Encodable {
                let clientID = "client"
                let subject = "subject"
                let tokens: ChatGPTOAuth.Tokens
                let block: String?
            }
            let tokens = ChatGPTOAuth.Tokens(
                access: "access", refresh: "same", identity: "identity", scopes: scopes,
                expires: Date.now.addingTimeInterval(expires), earliestRefresh: earliest)
            return String(decoding: try JSONEncoder().encode(Saved(tokens: tokens, block: block)), as: UTF8.self)
        }
        let scopes = [ChatGPTAuthorization.permission]
        initial = Mutex(try record(expires: -1, earliest: nil, scopes: scopes, block: nil))
        // The other copy renews while we wait. Start its short refresh window at the locked read.
        updated = {
            try record(
                expires: 30, earliest: Date.now.addingTimeInterval(20), scopes: permitted ? scopes : [], block: block)
        }
    }

    func key(for account: String) -> String? {
        initial.withLock { value in
            defer { value = nil }
            if let value { return value }
            do {
                return try updated()
            } catch {
                Issue.record(error)
                return nil
            }
        }
    }

    func setKey(_ key: String?, for account: String) throws { Issue.record("Overwrote the other copy's update") }
}

struct ChatGPTRenewalEligibilityTests {
    private let folder = TestFolder()

    private func accounts(block: String? = nil, permitted: Bool = true) throws -> ChatGPTAccounts {
        ChatGPTAccounts(
            keys: try UpdatedAccountKeys(block: block, permitted: permitted),
            http: ProviderTestHTTP { _ in
                Issue.record("Unexpected token exchange")
                throw URLError(.badURL)
            }, renewal: ChatGPTRenewalLock(folder: folder.url))
    }

    @Test(arguments: ["limit", "denied"])
    func blockedWhileWaiting(_ block: String) async throws {
        let account = try accounts(block: block)
        let expected: ChatGPTError = block == "limit" ? .usageLimit : .permission
        await #expect(throws: expected) { try await account.accessToken(for: UUID()) }
    }

    @Test func lostScopeWhileWaiting() async throws {
        let account = try accounts(permitted: false)
        await #expect(throws: ChatGPTError.permission) { try await account.accessToken(for: UUID()) }
    }

    @Test func refreshDeferredWhileWaiting() async throws {
        let account = try accounts()
        #expect(try await account.accessToken(for: UUID()) == "access")
    }
}
