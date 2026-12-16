import Foundation

/// A decision model that runs on this Mac: it reads one moment (text and pictures) and gives
/// each question a probability per option. Nothing it sees leaves the Mac. The assistant's
/// decision model (`MorseDecide`) turns the probabilities into answers; the engine that runs
/// the weights (`MorseSpeech.DownloadedDecider`) knows nothing about the questions' meaning.
public protocol LocalDecisionEngine: Sendable {
    /// The pinned weights are on disk. Loading still checks every file's hash.
    var isInstalled: Bool { get }
    /// Loads the weights ahead of the first question.
    func prewarm() async
    /// One row per question, in order: a probability per option, in the options' order,
    /// summing to 1, or an empty row for a question it couldn't ask (too many options, too
    /// long). Throws when the whole request failed.
    func probabilities(_ request: LocalDecisionRequest) async throws -> [[Double]]
}

/// What a local decision model is asked: one moment and its questions.
public struct LocalDecisionRequest: Sendable, Equatable {
    public struct Question: Sendable, Equatable {
        public var instructions: String
        /// What each option means, as the model reads it, lowest first for a scale.
        public var options: [String]

        public init(instructions: String, options: [String]) {
            self.instructions = instructions
            self.options = options
        }
    }

    /// What the questions are about, as text.
    public var state: String
    /// Encoded pictures (PNG or JPEG), oldest first.
    public var images: [Data]
    public var questions: [Question]

    public init(state: String, images: [Data] = [], questions: [Question]) {
        self.state = state
        self.images = images
        self.questions = questions
    }
}

/// Why a local decision failed as a whole.
public enum LocalDecisionError: Error, Equatable, Sendable {
    /// The weights aren't downloaded, or didn't match their hashes and were deleted.
    case unavailable
    /// The request can't be read: a picture that isn't one.
    case unsupported
}
