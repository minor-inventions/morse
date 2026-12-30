import Foundation
import MorseCore
import MorseText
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

    /// Observe a load without exposing the loader's error description.
    public enum LoadResult { case ready, failed, mismatch, cancelled }
    @ObservationIgnored public var onLoad: ((SpeechModel) -> (@MainActor (LoadResult) -> Void))?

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
        /// (about two minutes on an M1 Pro). A download in progress stays one.
        mutating func openingIsSlow() {
            if stage == .opening { stage = .preparing }
        }
    }

    /// Preferences key for the chosen model's id.
    public static let key = "speechModel"

    /// What dictation transcribes with right now. Nil until the first model loads.
    public var engine: (any SpeechToText)? {
        guard let loaded else { return nil }
        if active == .ultra { return UltraSpeech(base: loaded, mode: ultraMode) }
        return (loaded as? any PicksLanguage)?.speaking(cohereLanguage.rawValue) ?? loaded
    }
    private var loaded: (any SpeechToText)?
    private static let modeKey = "parakeetUltraMode"
    /// What Parakeet Ultra writes, picked or not. Changing it never loads anything.
    public private(set) var ultraMode: UltraMode
    /// What Cohere Nano listens for, in dictation and meetings.
    public var cohereLanguage: SpokenLanguage {
        didSet { defaults.set(cohereLanguage.rawValue, forKey: Self.languageKey) }
    }
    private static let languageKey = "cohereNanoLanguage"
    /// The model `engine` runs.
    public private(set) var active: SpeechModel?
    public var activeID: String? { active.map(savedID) }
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
    /// The load in progress is `moveFromClean`, which nobody asked for.
    public private(set) var moving = false
    /// Preferences keys: Clean is no longer left behind (it was, or the user picked for themselves), and
    /// how many launches have tried.
    static let movedKey = "movedFromClean"
    static let moveTriesKey = "moveFromCleanTries"
    static let moveTries = 3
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
        let saved = defaults.string(forKey: Self.key)
        chosen = saved.flatMap(SpeechModel.init(id:)) ?? .standard
        cohereLanguage = defaults.string(forKey: Self.languageKey).flatMap(SpokenLanguage.init(rawValue:)) ?? .english
        ultraMode =
            saved.flatMap(UltraMode.init(savedID:))
            ?? defaults.string(forKey: Self.modeKey).flatMap(UltraMode.init(rawValue:)) ?? .english
    }

    /// An inactive model can be configured without selecting or loading it.
    public func setUltraMode(_ mode: UltraMode) {
        guard loading == nil, mode != ultraMode else { return }
        ultraMode = mode
        defaults.set(mode.rawValue, forKey: Self.modeKey)
        if chosen == .ultra { save(chosen) }
    }

    /// What sets `model` apart, with what's been picked beside it.
    public func summary(of model: SpeechModel, ready: Bool) -> String {
        switch model.option {
        case .mode where ready: ultraMode.summary
        case .language where cohereLanguage != .english: "Listens for \(cohereLanguage.name)"
        default: model.summary
        }
    }

    /// Loads the saved choice. Call once at launch. If the user picks another
    /// model before it's loaded, waits for that one instead, so on return
    /// `engine` is set unless the latest load failed.
    public func start() async {
        await load(chosen)
        if engine == nil && loading != nil {
            await withCheckedContinuation { settled.append($0) }
        }
    }

    /// Switches to `model`. Returns once it's loaded, failed, or was replaced
    /// by a later choice.
    public func choose(_ model: SpeechModel) async {
        // Also for Clean itself, picked while Morse was leaving it.
        if model != chosen || moving { defaults.set(true, forKey: Self.movedKey) }
        await load(model)
    }

    /// Parakeet Clean was the default until Cohere Nano, and Morse saves the default as if it had
    /// been picked. So a Mac on Clean moves to the new default once, downloading it while Clean keeps
    /// dictating. A failed try says nothing and waits for the next launch, for up to `moveTries`
    /// launches. Picking a model, Clean included, ends it.
    ///
    /// With Clean, Parakeet Ultra writes up meetings in 25 languages. Nano would take that over and hear only
    /// English, so a Mac that `hasUltra`, or is downloading it, stays. Asked again once Nano is ready.
    public func moveFromClean(hasUltra: @escaping @MainActor () async -> Bool) async {
        guard !(await hasUltra()) else { return }
        let tries = defaults.integer(forKey: Self.moveTriesKey)
        guard chosen == .clean, active == .clean, loading == nil, !defaults.bool(forKey: Self.movedKey),
            tries < Self.moveTries
        else { return }
        defaults.set(tries + 1, forKey: Self.moveTriesKey)
        await load(.standard, movingUnless: hasUltra)
    }

    /// A move saves the choice only once the model is ready, so quitting halfway starts on Clean again.
    private func load(_ model: SpeechModel, movingUnless stays: (@MainActor () async -> Bool)? = nil) async {
        let moving = stays != nil
        let language = cohereLanguage
        guard model != loading?.model else {
            // Picked while it was already on its way.
            if self.moving, !moving {
                self.moving = false
                save(model)
            }
            return
        }
        self.moving = moving
        if !moving { save(model) }
        failure = nil
        failedCheck = false
        task?.cancel()
        task = nil
        slow?.cancel()
        slow = nil
        loading = nil
        generation += 1
        guard model != active else { return }

        let finish = onLoad?(model)
        var result = LoadResult.cancelled
        defer { finish?(result) }
        let mine = generation
        let id = savedID(model)
        loading = Loading(model: model, progress: 0)
        let loader = loader
        let task = Task { [weak self] in
            try await loader(model) { [weak self] step in
                guard let self, self.generation == mine, var loading = self.loading else { return }
                loading.update(step)
                if loading.stage != self.loading?.stage {
                    self.log.info(
                        "\(id, privacy: .public): \(String(describing: loading.stage), privacy: .public)")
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
            let stay = await stays?() ?? false
            guard generation == mine else { return }
            if self.moving, stay {
                self.moving = false
                loading = nil
                self.task = nil
                slow?.cancel()
                slow = nil
                settle()
                return
            }
            result = .ready
            if self.moving {
                defaults.set(true, forKey: Self.movedKey)
                // Clean hears English only, so a language left from trying Nano before isn't theirs now.
                if cohereLanguage == language { cohereLanguage = .english }
                save(model)
            }
            self.moving = false
            loaded = engine
            active = model
            loading = nil
            self.task = nil
            slow?.cancel()
            slow = nil
            settle()
            log.info("speech model: \(id, privacy: .public)")
        } catch {
            guard generation == mine else { return }
            loading = nil
            self.task = nil
            slow?.cancel()
            slow = nil
            result = error is ModelDidntMatch ? .mismatch : .failed
            if !self.moving {
                failure = "Couldn't load \(model.name): \(error.localizedDescription)"
                failedCheck = result == .mismatch
            }
            self.moving = false
            log.error("couldn't load \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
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
            self.log.info("\(self.savedID(model), privacy: .public): preparing, slow to open")
        }
    }

    private func settle() {
        for waiter in settled { waiter.resume() }
        settled = []
    }

    private func save(_ model: SpeechModel) {
        chosen = model
        // The mode outlives the choice, and Morse up to 0.3.6 saved it only in the choice's ID.
        if model == .ultra { defaults.set(ultraMode.rawValue, forKey: Self.modeKey) }
        defaults.set(savedID(model), forKey: Self.key)
    }

    /// `model` and Ultra's mode, as preferences and diagnostics write them.
    public func savedID(_ model: SpeechModel) -> String { model == .ultra ? ultraMode.savedID : model.id }
}

/// Each take retains its formatting even if the mode changes while audio is being processed.
struct UltraSpeech: SpeechToText {
    let base: any SpeechToText
    let mode: UltraMode
    var name: String { mode == .english ? base.name : "Parakeet Multilingual" }
    var style: TextRules { mode.style }

    func prepare(words: WordList) async { await base.prepare(words: words) }
    func transcribe(_ samples: [Float]) async throws -> String { try await base.transcribe(samples) }
    func transcribe(_ samples: [Float], words: WordList) async throws -> String {
        try await base.transcribe(samples, words: words)
    }
}
