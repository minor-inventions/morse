import MorseContext
import MorseCore

extension Walkthrough {
    /// Compare the original content before any pointer ink or model-only resizing.
    /// A lost picture is missing evidence, never a reason to advance a walkthrough.
    public struct Evidence: Sendable {
        private let text: Set<Int>
        private let picture: Int?

        public init(_ window: Screen) {
            var labels = Set<Int>()
            if let title = window.title, !title.isEmpty { labels.insert(title.hashValue) }
            for item in window.elements where item.role != "UserFocus" && !item.label.isEmpty {
                var contents = Hasher()
                contents.combine(item.role)
                contents.combine(item.label)
                labels.insert(contents.finalize())
            }
            text = labels
            picture = window.picture?.withUnsafeBytes { bytes in
                var pixels = Hasher()
                pixels.combine(bytes: bytes)
                return pixels.finalize()
            }
        }

        public func changed(from earlier: Self) -> Bool {
            // A shorter AX walk can lose any number of labels. Require new information.
            !text.isSubset(of: earlier.text)
                || (picture != nil && earlier.picture != nil && picture != earlier.picture)
        }
    }
}
