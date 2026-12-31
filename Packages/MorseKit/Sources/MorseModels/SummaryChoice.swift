import Foundation
import MorseModelCore
import Observation

/// What can write a meeting's notes. A model online is named with its account or address, so
/// permission to send a meeting to one is never permission to send it anywhere else.
public enum SummaryModel: Hashable, Sendable {
    /// Gemma, then Apple Intelligence.
    case onThisMac
    case api(CleanupProvider, String, address: String)
    case plan(UUID, String)

    public var id: String {
        switch self {
        case .onThisMac: "on-this-mac"
        case .api(_, let id, _), .plan(_, let id): id
        }
    }

    public var item: ProviderItem {
        switch self {
        case .onThisMac: .onDevice
        case .api(let provider, _, _): .api(provider)
        case .plan(let id, _): .chatGPT(id)
        }
    }

    private var provider: CleanupProvider? {
        switch self {
        case .onThisMac: nil
        case .api(let provider, _, _): provider
        case .plan: .openAI
        }
    }

    /// The settings Morse uses for it, when it's one Morse knows.
    var known: CleanupModel? { provider?.summaryModel(id) }

    /// One line on what it's like, shown under its name.
    public var purpose: String { known?.purpose ?? "" }

    /// The same account or server, whichever of its models.
    func sameDestination(as other: SummaryModel) -> Bool {
        if case .api(_, _, let here) = self, case .api(_, _, let there) = other, here != there { return false }
        return item == other.item
    }
}

/// The model picked for meeting summaries, saved apart from cleanup's. On this Mac until the user
/// picks another, and again whenever what's saved can't be read.
@MainActor @Observable
public final class SummaryChoice {
    public private(set) var model: SummaryModel
    /// The user's permission to send meetings to that account or server. A meeting keeps the one in force as
    /// it's recorded, and goes there only while this is still the same. Nil on this Mac.
    public private(set) var grant: UUID?

    private enum Keys {
        static let provider = "meetingSummaryProvider"
        static let model = "meetingSummaryModel"
        static let address = "meetingSummaryAddress"
        static let grant = "meetingSummaryGrant"
    }
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        model = .onThisMac
        guard let saved = defaults.string(forKey: Keys.grant).flatMap(UUID.init(uuidString:)),
            let provider = defaults.string(forKey: Keys.provider),
            let id = defaults.string(forKey: Keys.model), !id.isEmpty
        else { return }
        if let preset = CleanupProvider(id: provider), let address = defaults.string(forKey: Keys.address) {
            model = .api(preset, id, address: address)
        } else if provider.hasPrefix("chatGPT."), let account = UUID(uuidString: String(provider.dropFirst(8))) {
            model = .plan(account, id)
        }
        grant = model == .onThisMac ? nil : saved
    }

    func use(_ new: SummaryModel) {
        if new == .onThisMac { grant = nil } else if !new.sameDestination(as: model) { grant = UUID() }
        model = new
        let provider: String?
        var address: String?
        switch new {
        case .onThisMac: provider = nil
        case .api(let preset, _, let server): (provider, address) = (preset.id, server)
        case .plan(let id, _): provider = ProviderConnection.chatGPT(id).slot
        }
        for (key, value) in [
            (Keys.provider, provider), (Keys.model, provider == nil ? nil : new.id), (Keys.address, address),
            (Keys.grant, grant?.uuidString),
        ] {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }
}
