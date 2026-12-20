import Foundation
import MorseChatGPT
import MorseModelCore
import Observation

@MainActor @Observable
final class ChatGPT {
    private let keys = Keychain(service: "fyi.savi.morse.phone.dev.chatgpt")
    private let accounts: ChatGPTAccounts
    private let defaults = UserDefaults.standard
    private(set) var account: ChatGPTAccount?
    private(set) var models: [PlanCatalog.Entry] = []
    var model: String {
        didSet { defaults.set(model, forKey: "planModel") }
    }
    var connected: Bool { account?.status == .ready && !model.isEmpty }
    var signedIn: Bool { account != nil && account?.status != .signedOut }

    init() {
        accounts = ChatGPTAccounts(keys: keys)
        model = defaults.string(forKey: "planModel") ?? ""
        reload()
    }

    private func reload() {
        account = defaults.string(forKey: "planAccount").flatMap(UUID.init(uuidString:))
            .flatMap { ChatGPTAccounts.savedProfile($0, keys: keys) }
    }

    func signIn(open: @escaping @MainActor @Sendable (URL) -> Bool) async throws {
        let host = defaults.string(forKey: "planHost").flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(host.uuidString, forKey: "planHost")
        let profile = try await accounts.signIn(hostID: host, returning: signedIn ? account?.id : nil, open: open)
        defaults.set(profile.id.uuidString, forKey: "planAccount")
        account = profile
    }

    func resume() async throws {
        guard let account else { return }
        try await accounts.resume(account.id)
        reload()
    }

    func signOut() async throws -> Bool {
        guard let account else { return true }
        let revoked = try await accounts.signOut(account.id)
        models = []
        model = ""
        reload()
        return revoked
    }

    func loadModels() async throws {
        guard let account, account.status == .ready else { return }
        defer { reload() }
        let list = try await accounts.models(for: account.id)
        try Task.checkCancellation()
        models = list
        if !list.contains(where: { $0.slug == model }) { model = list.first?.slug ?? "" }
        if list.isEmpty { throw AssistantError.notSetUp("No models are available for this workspace.") }
    }

    /// How much of a request each model has turned down: first the quick setting, then the picture too.
    @ObservationIgnored private var limits: [String: Int] = [:]

    /// One turn: the task, and what's on screen while Morse is using an app. A phone's connection can
    /// drop in the middle of a task, and nothing has been touched while it waits, so it asks once more.
    func plan(_ turn: String, picture: Data?) async throws -> String {
        do { return try await ask(turn, picture: picture) } catch let error where Self.passing(error) {
            try await Task.sleep(for: .seconds(1))
            return try await ask(turn, picture: picture)
        }
    }

    private static func passing(_ error: Error) -> Bool {
        switch error as? AssistantError {
        case .offline, .unreachable, .timeout, .cutOff: true
        case .server(let status): status >= 500
        default: false
        }
    }

    private func ask(_ turn: String, picture: Data?) async throws -> String {
        guard let account, connected else { throw ChatGPTError.signIn }
        defer { reload() }
        let model = model
        for limit in (limits[model] ?? 0)...2 {
            do {
                let reply = try await accounts.reply(for: account.id, timeout: 30) {
                    PhonePrompt.body(turn: turn, picture: limit < 2 ? picture : nil, model: model, quick: limit < 1)
                }
                limits[model] = limit
                return reply
            } catch let error as AssistantError where limit < 2 {
                switch error {
                case .badModel, .notSetUp: continue
                default: throw error
                }
            }
        }
        throw AssistantError.badModel
    }

    static func message(_ error: Error) -> String {
        if let failure = error as? ChatGPTError {
            switch failure {
            case .usageLimit: return "Check your usage limit in ChatGPT, then tap Resume in Morse."
            case .signIn: return "Sign in again from ChatGPT in Morse."
            default: return failure.localizedDescription
            }
        }
        return (error as? AssistantError)?.spoken(provider: "ChatGPT") ?? "Couldn’t reach ChatGPT. Try again."
    }
}
