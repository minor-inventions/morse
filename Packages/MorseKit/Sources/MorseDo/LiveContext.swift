/// Only this session's most recent delegated request and outcome. No chat history or
/// provider-generated instructions are carried across sessions.
public struct LiveContext: Sendable {
    private var previous: String?
    private var result = ""

    public init() {}

    public mutating func request(_ current: String) -> String {
        defer {
            previous = current
            result = ""
        }
        guard let previous else { return current }
        return """
            Previous request (context only, do not repeat): \(previous)
            Previous outcome: \(result)
            Current request: \(current)
            """
    }

    public mutating func finished(_ text: String) {
        result = String(text.prefix(2000))
    }
}
