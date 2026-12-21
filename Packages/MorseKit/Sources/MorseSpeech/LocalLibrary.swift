import Foundation
import MorseCore
import MorseModels
import MorseVoice
import Observation

/// A download and an assignment are different operations. Two tasks (or speech modes)
/// can point to the same files, and downloading them never starts a microphone. App search indexes after download when enabled.
public enum LocalAsset: Hashable, Sendable {
    case speech(SpeechModel), text(LocalTextModel), voice(LocalVoice), appSearch

    public static var all: [LocalAsset] {
        SpeechModel.all.filter { $0 == $0.downloadModel }.map(Self.speech)
            + LocalTextModel.allCases.map(Self.text) + LocalVoice.allCases.map(Self.voice) + [.appSearch]
    }

    public var name: String {
        switch self {
        case .speech(let model): model.name
        case .text(let model): model.name
        case .voice(let voice): voice.name
        case .appSearch: "EmbeddingGemma 2"
        }
    }

    public var tasks: String {
        switch self {
        case .speech: "Speech to text"
        case .text: "Cleanup"
        case .voice: "Voice"
        case .appSearch: "Find apps, files, photos, videos and audio"
        }
    }

    var pins: [(PinnedModel, URL)] {
        switch self {
        case .speech(.cohereNano): return [Self.own(.cohereNano)]
        case .speech(let model):
            guard let pin = ParakeetSpeech.pinning(model)?.pinned else { return [] }
            return [(pin, KokoroVoice.models.appending(path: pin.folder))]
        case .text(.downloaded): return [Self.own(TextWeights.standard.pinned)]
        case .text(.apple): return []
        case .voice(.kokoro): return KokoroVoice.pins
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

    var installed: Bool {
        if self == .text(.apple) { return LocalTextModel.appleAvailable }
        return !pins.isEmpty && pins.allSatisfy { $0.isPresent(in: $1) }
    }

    func fetch(text: DownloadedText, progress: @escaping @Sendable (Double) -> Void) async throws {
        switch self {
        case .speech(let model):
            if model == .cohereNano {
                _ = try await CohereSpeech.download(store: CohereSpeech.store) { progress($0.fraction) }
            } else {
                try await ParakeetSpeech.download(model) { progress($0.fraction) }
            }
        case .text(.downloaded): try await text.download(progress: progress)
        case .text(.apple): throw CleanupError.localUnavailable
        case .voice(.kokoro): try await KokoroVoice.download()
        case .appSearch: try await AppEmbeddings.download(progress: progress)
        }
        guard installed else { throw CleanupError.localUnavailable }
    }
}

extension ProviderChoice {
    public var asset: LocalAsset? {
        switch self {
        case .speech(let model): return .speech(model.downloadModel)
        case .voice(let voice): return .voice(voice)
        case .localCleanup(let model): return .text(model)
        default: return nil
        }
    }
}

/// The same checked changes drive the download list and the final confirmation.
public struct ModelPlan: Sendable {
    public let selected: [ProviderChoice]
    public let downloads: [LocalAsset]
    /// Starting Assistant prepares the current voice, even as a fallback for a cloud voice.
    /// Choosing a different local voice already covers this in the explicit downloads.
    public let automaticVoice: LocalAsset?

    public init(
        _ proposals: [ProviderChoice], excluding: Set<ProviderTask>, voiceOnStart: LocalVoice? = nil,
        ready: (LocalAsset) -> Bool
    ) {
        selected = proposals.filter { !excluding.contains($0.task) }
        var seen = Set<LocalAsset>()
        downloads = selected.compactMap(\.asset).filter { seen.insert($0).inserted && !ready($0) }
        if let voiceOnStart, selected.contains(where: { $0.task == .assistant && $0.item != nil }),
            !selected.contains(where: { $0.task == .voice && $0.item == .onDevice }), !ready(.voice(voiceOnStart))
        {
            automaticVoice = .voice(voiceOnStart)
        } else {
            automaticVoice = nil
        }
    }

    /// Check all destinations before changing any. Starting the assistant also
    /// loads its voice, so commit a new voice before turning the assistant on.
    @MainActor public func validated(using settings: ProviderSettings) -> [ProviderChoice]? {
        guard !selected.isEmpty, downloads.isEmpty,
            Set(selected.map(\.task)).count == selected.count, selected.allSatisfy({ settings.isValid($0) })
        else { return nil }
        return selected.filter { $0.task != .assistant } + selected.filter { $0.task == .assistant }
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
    public private(set) var ready: Set<LocalAsset> = [] {
        didSet {
            if searchEnabled, oldValue.contains(.appSearch) != ready.contains(.appSearch) {
                appIndex?.installed(ready.contains(.appSearch))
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
    private let fetch: Loader
    private let replacing: @Sendable () -> Bool

    public convenience init(text: DownloadedText, appIndex: AppIndex? = nil) {
        self.init(appIndex: appIndex, replacing: { text.needsReplacing }) { asset, progress in
            try await asset.fetch(text: text, progress: progress)
        }
    }

    init(appIndex: AppIndex? = nil, replacing: @escaping @Sendable () -> Bool = { false }, fetch: @escaping Loader) {
        self.appIndex = appIndex
        self.replacing = replacing
        self.fetch = fetch
    }

    /// A Mac still cleaning with Qwen3 1.7B, the model Gemma 4 E2B replaced, downloads E2B
    /// in the background; Qwen3 keeps working until E2B loads, then it's removed. Only while
    /// cleanup uses it. A failed try waits for the next launch, for up to
    /// `replaceTries` launches (a full disk or a metered connection would fail every time); a
    /// Cancel stops it for good. Local models can still download it either way.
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

    /// Preferences keys: the user cancelled the download that replaces Qwen3, and how many
    /// launches have started it.
    static let keepReplaced = "keepQwen3"
    static let replaceAttempts = "replaceQwen3Attempts"
    static let replaceTries = 3

    public func refresh() async {
        await refresh { Set(LocalAsset.all.filter(\.installed)) }
    }

    func refresh(scan: @escaping @Sendable () -> Set<LocalAsset>) async {
        let revision = generation
        let installed = await Task.detached(priority: .utility, operation: scan).value
        guard !Task.isCancelled, generation == revision else { return }
        // Files can reach their final size before the download has verified their digests.
        ready = installed.filter { $0 != active }
    }

    @discardableResult
    public func download(_ asset: LocalAsset) -> Task<Void, Never>? {
        guard active == nil, !ready.contains(asset), asset != .text(.apple), LocalAsset.all.contains(asset) else {
            return nil
        }
        progress = nil
        failure = nil
        let finish = onDownload?(asset)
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
                ready.insert(asset)
                finish?(.ready)
            } catch {
                finish?(Task.isCancelled ? .cancelled : .failed)
                ready.remove(asset)
                if !Task.isCancelled { failure = asset }
            }
        }
        transfer = job
        return job
    }

    public func hasDownload(_ asset: LocalAsset) -> Bool {
        LocalAsset.all.contains(asset) && asset != .text(.apple)
            && (ready.contains(asset) || unfinishedRemovals.contains(asset))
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
            if !asset.installed { ready.remove(asset) }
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
