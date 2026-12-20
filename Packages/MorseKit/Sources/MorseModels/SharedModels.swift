import MorseChatGPT
import MorseCore
import MorseModelCore

// Keep the existing MorseModels API for Mac clients.
public typealias HTTP = MorseModelCore.HTTP
public typealias KeyStore = MorseModelCore.KeyStore
public typealias Keychain = MorseModelCore.Keychain
public typealias ChatGPTAccount = MorseChatGPT.ChatGPTAccount
public typealias ChatGPTAccounts = MorseChatGPT.ChatGPTAccounts
public typealias ChatGPTError = MorseChatGPT.ChatGPTError
public typealias AssistantError = MorseModelCore.AssistantError
public typealias CleanupError = MorseModelCore.CleanupError

extension Keychain {
    public init() {
        self.init(service: AppIdentity.current.keychainService)
    }
}
