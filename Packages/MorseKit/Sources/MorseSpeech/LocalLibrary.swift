import Foundation
import MorseCore
import MorseModels
import Observation

/// A download and an assignment are different operations. Two tasks (or speech modes)
/// can point to the same files, and downloading them never starts a microphone. App search indexes after download when enabled.
public enum LocalAsset: Hashable, Sendable {
    case speech(SpeechModel), text(LocalTextModel), gemma, appSearch

    public static var all: [LocalAsset] {
        SpeechModel.all.map(Self.speech)
            + LocalTextModel.allCases.map(Self.text) + [.gemma, .appSearch]
    }

    public var name: String {
        switch self {
        case .speech(let model): model.name
        case .text(let model): model.name
        case .gemma: TextWeights.standard.name
        case .appSearch: "EmbeddingGemma 2"
        }
    }

    public var tasks: String {
        switch self {
        case .speech: "Speech to text"
        case .text: "Cleanup"
        case .gemma: "Meeting notes and revisions"
        case .appSearch: "Find apps, meetings, files, photos, videos and audio"
        }
    }

    var pins: [(PinnedModel, URL)] {
        switch self {
        case .speech(let model):
            // FluidAudio keeps its models in its own folder.
            guard model.engine == .parakeet else { return [Self.own(model.pinned)] }
            return [(model.pinned, Leftovers.models.appending(path: model.pinned.folder))]
        case .text(.downloaded): return [Self.own(.openWhispr)]
        case .gemma: return [Self.own(TextWeights.standard.pinned)]
        case .text(.apple): return []
        case .appSearch: return [Self.own(.embeddingGemma)]
        }
    }

    private static func own(_ model: PinnedModel) -> (PinnedModel, URL) {
        (model, CohereSpeech.store.appending(path: model.folder))
    }

    public var source: URL? {
        guard let pin = pins.first?.0 else { return nil }
        return URL(string: "https://huggingface.co/\(pin.repo)/tree/\(pin.revision)")
    }

    public var bytes: Int {
        pins.reduce(0) { sum, pair in sum + pair.0.files.values.reduce(0) { $0 + $1.size } }
    }

    public var installed: Bool {
        if self == .text(.apple) { return LocalTextModel.appleAvailable }
        return !pins.isEmpty && pins.allSatisfy { $0.isPresent(in: $1) }
    }

    func fetch(text: DownloadedText, cleaner: OpenWhispr, progress: @escaping @Sendable (Double) -> Void) async throws {
        switch self {
        case .speech(let model): try await SpeechEngines.download(model) { progress($0.fraction) }
        case .text(.downloaded): try await cleaner.download(progress: progress)
        case .gemma: try await text.download(progress: progress)
        case .text(.apple): throw CleanupError.localUnavailable
        case .appSearch: try await AppEmbeddings.download(progress: progress)
        }
        guard installed else { throw CleanupError.localUnavailable }
    }
}

extension ProviderChoice {
    public var asset: LocalAsset? {
        switch self {
        case .speech(let model): return .speech(model)
        case .localCleanup(let model): return .text(model)
        default: return nil
        }
    }
}

extension ProviderChoice {
    /// Whether a review of several changes ticks it before the user does. Never one that sends out what other
    /// people said: that takes a tick of its own.
    var startsTicked: Bool {
        if case .summary(let model) = self { return model == .onThisMac }
        return true
    }
}

/// The same checked changes drive the checkboxes, the download list and the final confirmation.
public struct ModelPlan: Sendable {
    public let selected: [ProviderChoice]
    public let downloads: [LocalAsset]

    /// `ticks` holds only the boxes the user has changed.
    public init(
        _ proposals: [ProviderChoice], ticks: [ProviderTask: Bool],
        ready: (LocalAsset) -> Bool
    ) {
        selected = proposals.filter { ticks[$0.task] ?? $0.startsTicked }
        var seen = Set<LocalAsset>()
        downloads = selected.compactMap(\.asset).filter { seen.insert($0).inserted && !ready($0) }
    }

    public func localNote(hasWriter: @autoclosure () -> Bool) -> String? {
        guard !selected.isEmpty else { return nil }
        if selected.contains(.summary(.onThisMac)), !hasWriter() {
            return
                "Meetings will have transcripts only until you download Gemma 4 E2B in Local models or turn on Apple Intelligence."
        }
        return "These tasks run on this Mac."
    }

    /// Check all destinations before changing any.
    @MainActor public func validated(using settings: ProviderSettings) -> [ProviderChoice]? {
        guard !selected.isEmpty, downloads.isEmpty,
            Set(selected.map(\.task)).count == selected.count, selected.allSatisfy({ settings.isValid($0) })
        else { return nil }
        return selected
    }
}

@Observable @MainActor
public final class LocalLibrary {
    public enum TransferResult { case ready, failed, cancelled }
    @ObservationIgnored public var onDownload: ((LocalAsset) -> (@MainActor (TransferResult) -> Void))?
    public let appIndex: AppIndex?
    public var searchEnabled = true {
        didSet {
            if searchEnabled != oldValue && ready.contains(.appSearch) {
                appIndex?.installed(searchEnabled)
            }
        }
    }
    public var ready: Set<LocalAsset> {
        needsRepair(.text(.downloaded)) ? inventory.subtracting([.text(.downloaded)]) : inventory
    }

    public func needsRepair(_ asset: LocalAsset) -> Bool {
        asset == .text(.downloaded) && cleaner.needsRepair
    }

    private var inventory: Set<LocalAsset> = [] {
        didSet {
            if searchEnabled, oldValue.contains(.appSearch) != inventory.contains(.appSearch) {
                appIndex?.installed(inventory.contains(.appSearch))
            }
        }
    }
    public private(set) var active: LocalAsset?
    public private(set) var progress: Double?
    private var unfinishedRemovals: Set<LocalAsset> = []
    public private(set) var failure: LocalAsset?
    private var generation = 0
    private var transfer: Task<Void, Never>?

    typealias Loader = @Sendable (LocalAsset, @escaping @Sendable (Double) -> Void) async throws -> Void
    private let cleaner: OpenWhispr
    private let fetch: Loader
    private let replacing: @Sendable () -> Bool

    public convenience init(text: DownloadedText, cleaner: OpenWhispr = OpenWhispr(), appIndex: AppIndex? = nil) {
        self.init(
            cleaner: cleaner, appIndex: appIndex,
            replacing: {
                text.isInstalled
                    || TextWeights.qwen3.pinned.isPresent(
                        in: CohereSpeech.store.appending(path: TextWeights.qwen3.pinned.folder))
            }
        ) { asset, progress in
            try await asset.fetch(text: text, cleaner: cleaner, progress: progress)
        }
    }

    init(
        cleaner: OpenWhispr = OpenWhispr(), appIndex: AppIndex? = nil,
        replacing: @escaping @Sendable () -> Bool = { false }, fetch: @escaping Loader
    ) {
        self.cleaner = cleaner
        self.appIndex = appIndex
        self.replacing = replacing
        self.fetch = fetch
    }

    /// For existing local cleanup users only. Keep the old files and honor cancellation.
    @discardableResult
    public func replaceDownloadedText(inUse: Bool, defaults: UserDefaults) -> Task<Void, Never>? {
        let asset = LocalAsset.text(.downloaded)
        let tries = defaults.integer(forKey: Self.replaceAttempts)
        guard inUse, replacing(), !defaults.bool(forKey: Self.keepReplaced), tries < Self.replaceTries,
            let job = download(asset)
        else { return nil }
        defaults.set(tries + 1, forKey: Self.replaceAttempts)
        return Task {
            await job.value
            if !ready.contains(asset), failure != asset { defaults.set(true, forKey: Self.keepReplaced) }
        }
    }

    /// Preferences keys: the user cancelled the download that installs OpenWhispr, and how many
    /// launches have started it.
    static let keepReplaced = "skipOpenWhispr"
    static let replaceAttempts = "openWhisprAttempts"
    static let replaceTries = 3

    public func refresh() async {
        await refresh { Set(LocalAsset.all.filter(\.installed)) }
    }

    func refresh(scan: @escaping @Sendable () -> Set<LocalAsset>) async {
        let revision = generation
        let installed = await Task.detached(priority: .utility, operation: scan).value
        guard !Task.isCancelled, generation == revision else { return }
        // Files can reach their final size before the download has verified their digests.
        inventory = installed.filter { $0 != active }
    }

    @discardableResult
    public func download(_ asset: LocalAsset) -> Task<Void, Never>? {
        guard active == nil, !ready.contains(asset), asset != .text(.apple), LocalAsset.all.contains(asset) else {
            return nil
        }
        progress = nil
        failure = nil
        let finish = onDownload?(asset)
        inventory.remove(asset)
        active = asset
        generation += 1
        let mine = generation
        let report: @Sendable (Double) -> Void = { [weak self] value in
            Task { @MainActor in
                guard let self, self.generation == mine else { return }
                self.progress = max(self.progress ?? 0, min(value, 1))
            }
        }
        let job = Task {
            defer {
                active = nil
                transfer = nil
                generation += 1
            }
            do {
                try Task.checkCancellation()
                try await fetch(asset, report)
                try Task.checkCancellation()
                unfinishedRemovals.remove(asset)
                inventory.insert(asset)
                finish?(.ready)
            } catch {
                finish?(Task.isCancelled ? .cancelled : .failed)
                inventory.remove(asset)
                if !Task.isCancelled { failure = asset }
            }
        }
        transfer = job
        return job
    }

    public func hasDownload(_ asset: LocalAsset) -> Bool {
        LocalAsset.all.contains(asset) && asset != .text(.apple)
            && (inventory.contains(asset) || unfinishedRemovals.contains(asset) || needsRepair(asset))
    }

    func canRemove(_ asset: LocalAsset, inUse: LocalModelUse) -> Bool {
        hasDownload(asset) && active == nil && !inUse.protected.contains(asset)
            && (asset != .appSearch || !searchEnabled)
    }

    /// Selection and download state must still permit removal when the dialog is confirmed.
    public func remove(_ asset: LocalAsset, inUse: LocalModelUse) throws {
        guard canRemove(asset, inUse: inUse) else { throw CocoaError(.fileWriteNoPermission) }
        generation += 1
        defer {
            if !asset.installed { inventory.remove(asset) }
        }
        do {
            try ModelRemoval.delete(asset.pins)
            unfinishedRemovals.remove(asset)
        } catch {
            unfinishedRemovals.insert(asset)
            throw error
        }
    }

    public func cancel() { transfer?.cancel() }
}
