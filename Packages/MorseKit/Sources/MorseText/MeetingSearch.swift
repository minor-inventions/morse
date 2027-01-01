import MorseTextCore

/// Finds what was said in meetings. Core decides what answers a question, for the `morse` command too.
public enum MeetingSearch {
    public struct Document: Sendable {
        let title: String
        let lines: [(speaker: String, text: String)]
        let notes: String

        public init(title: String, lines: [(speaker: String, text: String)], notes: String) {
            (self.title, self.lines, self.notes) = (title, lines, notes)
        }
    }

    public struct Found: Equatable, Sendable {
        /// Which document, and where in its lines. No line for its notes, or the meeting itself.
        public let document: Int
        public let line: Int?
        /// Both empty for the meeting itself.
        public let speaker: String
        public let text: String
    }

    /// Best first. Nil if it failed. Slow with many meetings: never on the main thread.
    public static func find(_ question: String, in documents: [Document]) -> [Found]? {
        var bytes: [UInt8] = []
        for document in documents {
            bytes.add(document.title)
            bytes.add(document.lines.count)
            for line in document.lines {
                bytes.add(line.speaker)
                bytes.add(line.text)
            }
            bytes.add(document.notes)
        }
        var result = Core.with(question) { text, count in
            Core.result("meeting search", room: 4096) {
                morse_text_meeting_search(text, count, bytes, bytes.count, 3, 2, 130, $0, $1)
            }
        }
        return result?.list {
            let document = $0.number(), line = $0.number()
            return Found(document: document, line: line == 0 ? nil : line - 1, speaker: $0.string(), text: $0.string())
        }
    }
}
