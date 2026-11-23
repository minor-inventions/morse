import Foundation
import MorseContext
import MorseCore
import MorseSpeech

/// What the user wants done with what they said. Dictation is the only one today.
public enum Mode: Sendable, Equatable {
    case dictate
}

/// What the user was looking at when they pressed the key. Read on keypress only.
public struct Context: Sendable, Equatable {
    public var frontApp: FrontApp?

    public init(frontApp: FrontApp? = nil) {
        self.frontApp = frontApp
    }
}

/// What to do with a clip: paste some text, or why not.
public enum Outcome: Sendable, Equatable {
    case paste(String)
    case skip(Skip)
}

public enum Skip: Sendable, Equatable {
    /// Exact zeros: macOS is blocking the microphone.
    case micBlocked
    /// Too quiet or too short to be speech.
    case silence
    /// The model heard sound but no words.
    case noWords
}

public struct Dictation: Sendable, Equatable {
    public let outcome: Outcome
    /// Time spent in the speech model, or nil if the clip never reached it.
    public let took: Duration?
}

/// The steps between letting go of the key and pasting: check the clip is
/// speech, transcribe it, decide what to paste. No mic, window or clipboard,
/// so it runs the same in the app, in tests and in `just eval`.
public struct Pipeline: Sendable {
    public let speech: any SpeechToText

    public init(speech: any SpeechToText) {
        self.speech = speech
    }

    /// `samples` are 16 kHz mono. Throws if the speech model fails.
    public func run(_ samples: [Float], context: Context, mode: Mode) async throws -> Dictation {
        // Too short to tell a blocked mic from a quick press.
        guard samples.count >= Audio.shortest else { return Dictation(outcome: .skip(.silence), took: nil) }
        let level = Audio.loudness(samples)
        if level == 0 { return Dictation(outcome: .skip(.micBlocked), took: nil) }
        guard level >= Audio.silence else {
            return Dictation(outcome: .skip(.silence), took: nil)
        }

        let started = ContinuousClock.now
        let text = try await speech.transcribe(samples)
        let took = started.duration(to: .now)
        return Dictation(outcome: text.isEmpty ? .skip(.noWords) : .paste(text), took: took)
    }
}
