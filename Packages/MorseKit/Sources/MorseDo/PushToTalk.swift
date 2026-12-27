import Foundation

/// The do-it key's take, from the press to the words a request runs on. One state for the
/// key and the mic together, so a late transcript, a release macOS never delivered or a take
/// past `longest` can't start a request nobody asked for. The app feeds it the key, Esc and
/// the mic's results, and does the step each returns.
public struct PushToTalk: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case idle
        /// The key is down and the mic on.
        case held(pressed: ContinuousClock.Instant)
        /// The key went up; the whole take is being transcribed.
        case transcribing(released: ContinuousClock.Instant)
    }

    public enum Failure: Equatable, Sendable {
        case recording(SpokenTask.Problem), tooLong, recognition

        public var line: String {
            switch self {
            case .recording(.tooShort): "Hold the shortcut while you speak, then release it."
            case .recording(.quiet), .recording(.nothingHeard): "Didn't catch that."
            case .recording(.interrupted): "The microphone stopped. Try again."
            case .recognition: "Couldn't transcribe that. Try again."
            case .tooLong: "That went past \(Int(PushToTalk.longest)) seconds, so Morse did nothing. Say it shorter."
            }
        }
    }

    public enum Step: Equatable, Sendable {
        /// Turn the mic on, dropping any earlier take.
        case listen
        /// The key went up after `held`: transcribe the whole take.
        case finish(held: Duration)
        /// Turn the mic off and drop the take: nothing runs.
        case drop
        /// Carry out what was said; `released` is when the key went up.
        case run(String, released: ContinuousClock.Instant)
        /// Nothing runs, and why.
        case fail(Failure)
    }

    /// Seconds: a take that goes past this is dropped, never carried out cut short.
    public static let longest = 30.0

    public private(set) var state: State = .idle

    public init() {}

    /// The key went down. A repeat while held changes nothing.
    public mutating func keyDown(at now: ContinuousClock.Instant) -> Step? {
        if case .held = state { return nil }
        state = .held(pressed: now)
        return .listen
    }

    public mutating func keyUp(at now: ContinuousClock.Instant) -> Step? {
        guard case .held(let pressed) = state else { return nil }
        guard now - pressed <= .seconds(Self.longest) else { return tooLong() }
        state = .transcribing(released: now)
        return .finish(held: now - pressed)
    }

    /// Esc, a settings change, or dictation taking the mic.
    public mutating func drop() -> Step? {
        guard state != .idle else { return nil }
        state = .idle
        return .drop
    }

    /// The take went past `longest` with the key still down.
    public mutating func tooLong() -> Step? {
        guard case .held = state else { return nil }
        state = .idle
        return .fail(.tooLong)
    }

    /// The mic's answer: the take's words once the key is up, or why there are none (the mic
    /// can fail while the key is still down).
    public mutating func heard(_ result: Result<String, any Error>) -> Step? {
        switch (state, result) {
        case (.transcribing(let released), .success(let text)):
            state = .idle
            return .run(text, released: released)
        case (.held, .failure(let error)), (.transcribing, .failure(let error)):
            state = .idle
            if error is SpokenTask.TooLong { return .fail(.tooLong) }
            if let problem = error as? SpokenTask.Problem { return .fail(.recording(problem)) }
            return .fail(.recognition)
        default:
            return nil
        }
    }
}
