import MorseCore

extension Walkthrough {
    /// Compare the original content before any pointer ink or model-only resizing.
    /// A lost picture is missing evidence, never a reason to advance a walkthrough.
    public struct Evidence: Sendable {
        private let text: Int?
        private let picture: Int?

        public init(_ window: Screen) {
            var contents = Hasher()
            contents.combine(window.app)
            contents.combine(window.title)
            var hasText = false
            for item in window.elements where item.role != "UserFocus" {
                hasText = true
                contents.combine(item.role)
                contents.combine(item.label)
            }
            text = hasText ? contents.finalize() : nil
            picture = window.picture?.withUnsafeBytes { bytes in
                var pixels = Hasher()
                pixels.combine(bytes: bytes)
                return pixels.finalize()
            }
        }

        public func changed(from earlier: Self) -> Bool {
            (text != nil && text != earlier.text)
                || (picture != nil && earlier.picture != nil && picture != earlier.picture)
        }
    }
}
