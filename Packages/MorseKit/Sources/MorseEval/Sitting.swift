import Foundation

/// Everything `just record-evals` records in one go: the dictation prompts (issue #12)
/// and the messy dictations the cleanup gate and meaning guard need (`docs/quality/scoreboard.md`). Each set's
/// clips go in their own folder under Application Support, never in the repo.
public struct Sitting: Sendable {
    public struct Part: Sendable {
        public let name: String
        public let prompts: [Prompt]
        /// The set file's place, kept with the recordings.
        public let place: String?
        public let recordings: Recordings
        /// What to say before this part starts.
        public let intro: String

        public init(
            name: String, prompts: [Prompt], place: String?, recordings: Recordings, intro: String
        ) {
            self.name = name
            self.prompts = prompts
            self.place = place
            self.recordings = recordings
            self.intro = intro
        }
    }

    public let parts: [Part]

    public init(parts: [Part]) {
        self.parts = parts
    }

    /// The two sets from `evals`, recorded into `recordings` (Application Support by default).
    public static func standard(evals: URL, recordings: Recordings = .standard) throws -> Sitting {
        func load(_ file: String) throws -> TestSet { try TestSet.load(evals.appendingPathComponent(file)) }
        let synthetic = try load("synthetic.json")
        let messy = try load("mine-messy.json")
        return Sitting(parts: [
            Part(
                name: "synthetic", prompts: synthetic.prompts, place: synthetic.place, recordings: recordings,
                intro: "Part 1 of 2: dictation. Read each line as you'd dictate it, then press Return."),
            Part(
                name: "messy", prompts: messy.prompts, place: messy.place, recordings: recordings.part("messy"),
                intro: """
                    Part 2 of 2: messy dictation. Say each line the way you really talk, ums and \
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
    /// Return (5 s), saying it (2.5 words a second),
    /// and a second for the Return that stops it.
    public var estimatedMinutes: Double {
        var seconds = 0.0
        for part in parts {
            for prompt in part.prompts {
                let words = (prompt.say ?? prompt.expected).split(separator: " ").count
                seconds += 6 + Double(words) / 2.5
            }
        }
        return seconds / 60
    }
}
