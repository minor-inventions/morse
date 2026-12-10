import Foundation

/// Everything `just record-evals` records in one go: the dictation prompts (issue #12),
/// the spoken questions for tuning when a turn ends (ADR 0035), and the messy dictations
/// the cleanup gate and meaning guard need (`docs/quality/scoreboard.md`). Each set's
/// clips go in their own folder under Application Support, never in the repo.
public struct Sitting: Sendable {
    /// How a take stops.
    public enum Stop: Sendable, Equatable {
        /// Return, as dictation ends on a key.
        case key
        /// By itself after a quiet stretch (`TakeEnd`), keeping the real pause after the
        /// question.
        case quiet
    }

    public struct Part: Sendable {
        public let name: String
        public let prompts: [Prompt]
        /// The set file's place, kept with the recordings.
        public let place: String?
        public let recordings: Recordings
        public let stop: Stop
        /// What to say before this part starts.
        public let intro: String

        public init(
            name: String, prompts: [Prompt], place: String?, recordings: Recordings, stop: Stop, intro: String
        ) {
            self.name = name
            self.prompts = prompts
            self.place = place
            self.recordings = recordings
            self.stop = stop
            self.intro = intro
        }
    }

    public let parts: [Part]

    public init(parts: [Part]) {
        self.parts = parts
    }

    /// The three sets from `evals`, recorded into `recordings` (Application Support by default).
    public static func standard(evals: URL, recordings: Recordings = .standard) throws -> Sitting {
        func load(_ file: String) throws -> TestSet { try TestSet.load(evals.appendingPathComponent(file)) }
        let synthetic = try load("synthetic.json")
        let questions = try load("questions-mine.json")
        let messy = try load("mine-messy.json")
        return Sitting(parts: [
            Part(
                name: "synthetic", prompts: synthetic.prompts, place: synthetic.place, recordings: recordings,
                stop: .key,
                intro: "Part 1 of 3: dictation. Read each line as you'd dictate it, then press Return."),
            Part(
                name: "questions", prompts: questions.prompts, place: questions.place,
                recordings: recordings.part("questions"), stop: .quiet,
                intro: """
                    Part 2 of 3: questions for the assistant. Start with "Hey Jarvis", ask as you would \
                    about your screen, then stay quiet: the recording stops by itself. Where you see …, \
                    pause about a second, as if you were thinking.
                    """),
            Part(
                name: "messy", prompts: messy.prompts, place: messy.place, recordings: recordings.part("messy"),
                stop: .key,
                intro: """
                    Part 3 of 3: messy dictation. Say each line the way you really talk, ums and \
                    corrections included, then press Return.
                    """),
        ])
    }

    /// The part and prompt with this id, for `--redo`.
    public func find(_ id: String) -> (part: Part, prompt: Prompt)? {
        for part in parts {
            if let prompt = part.prompts.first(where: { $0.id == id }) { return (part, prompt) }
        }
        return nil
    }

    /// A rough guess at the whole sitting, without redos: reading each line and pressing
    /// Return (5 s), saying it (2.5 words a second), the thinking pause where there is one,
    /// and the stop (a second for Return, or the quiet stretch).
    public var estimatedMinutes: Double {
        var seconds = 0.0
        for part in parts {
            for prompt in part.prompts {
                let words = (prompt.say ?? prompt.expected).split(separator: " ").count
                seconds += 5 + Double(words) / 2.5 + (prompt.pauseAfter == nil ? 0 : 1)
                seconds += part.stop == .key ? 1 : TakeEnd.quietAfter + 0.5
            }
        }
        return seconds / 60
    }
}
