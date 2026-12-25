import MorseDictation
import MorseSpeech

/// Whether Morse can dictate, as its speech model loads, fails and loads again. `AppModel`
/// hands over every finished load and every dismissed problem, and shows what comes back.
public struct DictationReadiness: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case modelReady
        case modelFailed(Problem)
        /// The user closed the problem, or it was fixed.
        case dismissed

        /// Nil for a load another choice replaced: that one reports for itself.
        public init?(_ result: SpeechModels.LoadResult) {
            switch result {
            case .ready: self = .modelReady
            case .failed: self = .modelFailed(.modelFailed)
            case .mismatch: self = .modelFailed(.modelDidntMatch)
            case .cancelled: return nil
            }
        }
    }

    public private(set) var phase: Pill.Phase
    /// Set only while `phase` is `.problem`.
    public private(set) var problem: Problem?
    /// There's a model to dictate with, whatever a later load did.
    public private(set) var hasModel: Bool

    public init(phase: Pill.Phase, problem: Problem? = nil, hasModel: Bool) {
        self.phase = phase
        self.problem = problem
        self.hasModel = hasModel
    }

    public func after(_ event: Event) -> Self {
        var next = self
        switch event {
        case .modelReady:
            next.hasModel = true
            if phase == .loading || problem?.isModel == true { next.show(.idle) }
        case .modelFailed(let failure):
            // A failed switch keeps the model already loaded.
            if !hasModel, phase == .loading || phase == .problem { next.show(.problem, failure) }
        case .dismissed:
            if phase == .problem { next.show(hasModel ? .idle : .loading) }
        }
        return next
    }

    private mutating func show(_ phase: Pill.Phase, _ problem: Problem? = nil) {
        self.phase = phase
        self.problem = problem
    }
}

extension Problem {
    /// A model that loads fixes these. Any other problem outlasts it.
    fileprivate var isModel: Bool { self == .modelFailed || self == .modelDidntMatch }
}
