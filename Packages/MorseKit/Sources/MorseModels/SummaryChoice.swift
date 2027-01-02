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
    /// Earlier permissions promised the provider only the transcript.
    package private(set) var sharesHighlights = false
    /// The user has picked a provider's model at some time, or said they'd rather not be offered one.
    public internal(set) var settled: Bool

    /// One value, so quitting part-way through a change can't give one account another's permission.
    private struct Saved: Codable {
        let provider: String
        let model: String
        var address: String?
        let grant: UUID
        var sharesHighlights: Bool?
    }
    private static let key = "meetingSummary"
    private static let settledKey = "meetingSummarySettled"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        model = .onThisMac
        settled = defaults.bool(forKey: Self.settledKey)
        guard let saved = defaults.data(forKey: Self.key).flatMap({ try? JSONDecoder().decode(Saved.self, from: $0) }),
            !saved.model.isEmpty
        else { return }
        if let preset = CleanupProvider(id: saved.provider), let address = saved.address {
            model = .api(preset, saved.model, address: address)
        } else if saved.provider.hasPrefix("chatGPT."),
            let account = UUID(uuidString: String(saved.provider.dropFirst(8)))
        {
            model = .plan(account, saved.model)
        }
        grant = model == .onThisMac ? nil : saved.grant
        sharesHighlights = grant != nil && saved.sharesHighlights == true
        if grant != nil { settle() }
    }

    /// Never offer a provider for summaries again.
    package func settle() {
        settled = true
        defaults.set(true, forKey: Self.settledKey)
    }

    func use(_ new: SummaryModel) {
        if new == .onThisMac {
            grant = nil
            sharesHighlights = false
        } else if !new.sameDestination(as: model) {
            grant = UUID()
            sharesHighlights = true
        }
        model = new
        if new != .onThisMac { settle() }
        let saved: Saved? = grant.flatMap { grant in
            switch new {
            case .onThisMac: nil
            case .api(let preset, let id, let server):
                Saved(provider: preset.id, model: id, address: server, grant: grant, sharesHighlights: sharesHighlights)
            case .plan(let account, let id):
                Saved(
                    provider: ProviderConnection.chatGPT(account).slot, model: id, grant: grant,
                    sharesHighlights: sharesHighlights)
            }
        }
        if let data = saved.flatMap({ try? JSONEncoder().encode($0) }) {
            defaults.set(data, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}
