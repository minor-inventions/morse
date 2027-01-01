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

        fileprivate func add(to bytes: inout [UInt8]) {
            bytes.add(title)
            bytes.add(lines.count)
            for line in lines {
                bytes.add(line.speaker)
                bytes.add(line.text)
            }
            bytes.add(notes)
        }

        private var bytes: [UInt8] {
            var bytes: [UInt8] = []
            add(to: &bytes)
            return bytes
        }

        /// What a model reads to make its print.
        public var passages: [String] {
            let bytes = bytes
            var result = Core.result("meeting passages", room: bytes.count * 3 + 64) {
                morse_text_passages(bytes, bytes.count, $0, $1)
            }
            return result?.list { $0.string() } ?? []
        }

        /// What search keeps to find it by meaning: `numbers` is the model's for each passage, one after another.
        public func print(_ numbers: [Float], model: String) -> [UInt8]? {
            let bytes = bytes
            return Core.with(model) { name, count in
                Core.result("meeting print", room: numbers.count * 2 + 64) {
                    morse_text_print(bytes, bytes.count, name, count, numbers, numbers.count, $0, $1)
                }
            }.map { Array($0.bytes) }
        }

        /// Whether a print is this model's, of what the meeting says now.
        public func fits(_ print: [UInt8], model: String) -> Bool {
            let bytes = bytes
            return Core.with(model) { morse_text_print_fits(bytes, bytes.count, $0, $1, print, print.count) } == 1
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

    /// Whether a question says enough to be asked by meaning. If not, the model isn't needed.
    public static func hasMeaning(_ question: String) -> Bool {
        Core.with(question) { morse_text_has_meaning($0, $1) } == 1
    }

    /// Best first. Nil if it failed. By meaning too with `asked`, a model's numbers for the question, and each
    /// document's print, if it has one. Slow with many meetings: never on the main thread.
    public static func find(
        _ question: String, in documents: [Document], asked: [Float] = [], prints: [[UInt8]?] = []
    ) -> [Found]? {
        var bytes: [UInt8] = []
        for document in documents { document.add(to: &bytes) }
        let sizes = prints.map { UInt64($0?.count ?? 0) }
        var joined: [UInt8] = []
        joined.reserveCapacity(Int(sizes.reduce(0, +)))
        for print in prints { if let print { joined += print } }
        var result = Core.with(question) { text, count in
            Core.result("meeting search", room: 4096) {
                morse_text_meeting_search(
                    text, count, bytes, bytes.count, asked, asked.count, joined, joined.count, sizes, sizes.count,
                    3, 2, 130, $0, $1)
            }
        }
        return result?.list {
            let document = $0.number(), line = $0.number()
            return Found(document: document, line: line == 0 ? nil : line - 1, speaker: $0.string(), text: $0.string())
        }
    }
}
