import Foundation
import MorseCore
import Observation

/// Which speech model dictation uses, and switching between them.
///
/// A switch takes effect without a restart. A model that isn't downloaded yet
/// downloads in the background while dictation keeps using `engine`, the model
/// already loaded; it changes over only once the new one is ready.
@MainActor
@Observable
public final class SpeechModels {
    /// Downloads (if needed) and loads a model, reporting each step.
    public typealias Loader =
        @Sendable (SpeechModel, _ progress: @escaping @MainActor @Sendable (LoadStep) -> Void) async throws ->
        any SpeechToText

    public struct Loading: Equatable, Sendable {
        public var model: SpeechModel
        /// 0...1, for the whole load: download (if any) and getting the model ready.
        public var progress: Double
        public var stage: Stage = .opening

        public enum Stage: Equatable, Sendable {
            /// Loading from files already on the Mac: about a second, nothing to show.
            case opening
            /// Files are arriving.
            case downloading
            /// macOS is getting the model ready to run: after a download, or when opening
            /// runs past `SpeechModels.slowOpen` because macOS is compiling it again.
            case preparing
        }

        public init(model: SpeechModel, progress: Double, stage: Stage = .opening) {
            self.model = model
            self.progress = progress
            self.stage = stage
        }

        /// Steps can arrive out of order: progress only moves forward, and an older
        /// step never undoes a newer one.
        mutating func update(_ step: LoadStep) {
            guard step.fraction >= progress else { return }
            progress = step.fraction
            if step.downloading {
                stage = .downloading
            } else if stage == .downloading && step.last {
                stage = .preparing
            }
        }

        /// Opening has run past `slowOpen`: macOS is compiling the model for the Neural
        /// Engine again, after a macOS update or once it cleared its caches for space
        /// (about a minute and a half on an M1 Pro). A download in progress stays one.
        mutating func openingIsSlow() {
            if stage == .opening { stage = .preparing }
        }
    }

    /// Preferences key for the chosen model's id.
    public static let key = "speechModel"

    /// What dictation transcribes with right now. Nil until the first model loads.
    public private(set) var engine: (any SpeechToText)?
    /// The model `engine` runs.
    public private(set) var active: SpeechModel?
    /// What the user picked. Saved, so it survives a restart.
    public private(set) var chosen: SpeechModel
    /// The model being downloaded and loaded, if any.
    public private(set) var loading: Loading?
    /// Why the last switch failed, if it did.
    public private(set) var failure: String?
    /// The last switch failed because the download didn't match Morse's hashes (`PinnedModel`).
    public private(set) var failedCheck = false

    private let defaults: UserDefaults
    private let loader: Loader
    private var task: Task<any SpeechToText, any Error>?
    /// Shows a slow open as preparing (`slowOpen`).
    private var slow: Task<Void, Never>?
    private let sleeper: any Sleeper
    private var generation = 0
    /// `start()` callers waiting for the latest load to finish or fail.
    private var settled: [CheckedContinuation<Void, Never>] = []
    private let log = Log.make("speech")

    /// How long opening a model already on the Mac takes before it shows as preparing,
    /// counted from the load's first step that isn't a download. A cached open takes about a
    /// second; macOS compiling the model again takes far longer.
    static let slowOpen: Duration = .seconds(5)

    public init(defaults: UserDefaults = .standard, sleeper: any Sleeper = .real, loader: @escaping Loader) {
        self.defaults = defaults
        self.sleeper = sleeper
        self.loader = loader
        chosen = defaults.string(forKey: Self.key).flatMap(SpeechModel.init(id:)) ?? .standard
    }

    /// Loads the saved choice. Call once at launch. If the user picks another
    /// model before it's loaded, waits for that one instead, so on return
    /// `engine` is set unless the latest load failed.
    public func start() async {
        await choose(chosen)
        if engine == nil && loading != nil {
            await withCheckedContinuation { settled.append($0) }
        }
    }

    /// Switches to `model`. Returns once it's loaded, failed, or was replaced
    /// by a later choice.
    public func choose(_ model: SpeechModel) async {
        guard model != loading?.model else { return }
        save(model)
        failure = nil
        failedCheck = false
        task?.cancel()
        task = nil
        slow?.cancel()
        slow = nil
        loading = nil
        generation += 1
        guard model != active else { return }

        let mine = generation
        loading = Loading(model: model, progress: 0)
        let loader = loader
        let task = Task { [weak self] in
            try await loader(model) { [weak self] step in
                guard let self, self.generation == mine, var loading = self.loading else { return }
                loading.update(step)
                if loading.stage != self.loading?.stage {
                    self.log.info(
                        "\(model.id, privacy: .public): \(String(describing: loading.stage), privacy: .public)")
                }
                self.loading = loading
                // Files on the Mac and being opened: time it. Never while waiting on a server.
                if !step.downloading, loading.stage == .opening, self.slow == nil { self.timeOpening(model, mine) }
            }
        }
        self.task = task

        do {
            let engine = try await task.value
            guard generation == mine else { return }
            self.engine = engine
            active = model
            loading = nil
            self.task = nil
            slow?.cancel()
            slow = nil
            settle()
            log.info("speech model: \(model.id, privacy: .public)")
        } catch {
            guard generation == mine else { return }
            loading = nil
            self.task = nil
            slow?.cancel()
            slow = nil
            failure = "Couldn't load \(model.name): \(error.localizedDescription)"
            failedCheck = error is ModelDidntMatch
            log.error("couldn't load \(model.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            if let active { save(active) }
            settle()
        }
    }

    /// Shows an open that runs past `slowOpen` as preparing.
    private func timeOpening(_ model: SpeechModel, _ mine: Int) {
        slow = Task { [weak self, sleeper] in
            try? await sleeper.sleep(for: Self.slowOpen)
            guard !Task.isCancelled, let self, self.generation == mine, var loading = self.loading else { return }
            loading.openingIsSlow()
            guard loading != self.loading else { return }
            self.loading = loading
            self.log.info("\(model.id, privacy: .public): preparing, slow to open")
        }
    }

    private func settle() {
        for waiter in settled { waiter.resume() }
        settled = []
    }

    private func save(_ model: SpeechModel) {
        chosen = model
        defaults.set(model.id, forKey: Self.key)
    }
}

extension Pill.Download {
    /// The speech model downloading or being made ready, as the pill shows it: nil while a
    /// model already on the Mac opens as usual.
    public init?(loading: SpeechModels.Loading?) {
        switch loading?.stage {
        case .downloading: self = .downloading(loading?.progress ?? 0)
        case .preparing: self = .preparing
        case .opening, nil: return nil
        }
    }
}
