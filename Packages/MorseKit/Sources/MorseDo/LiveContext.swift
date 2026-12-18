/// Only this session’s last delegated task, including answers to its open questions.
public struct LiveContext: Sendable {
    private var previous: String?
    private var result = ""
    private var awaitingAnswer = false

    public init() {}

    public mutating func request(_ current: String) -> String {
        defer {
            if awaitingAnswer, let previous {
                let answer = "\nQuestion: \(result)\nAnswer: \(current)"
                self.previous = previous.count + answer.count <= 8192 ? previous + answer : current
            } else {
                previous = current
            }
            result = ""
            awaitingAnswer = false
        }
        guard let previous else { return current }
        if awaitingAnswer {
            return """
                Open request: \(previous)
                Your question: \(result)
                User's reply or new request: \(current)
                """
        }
        return """
            Previous request (context only, do not repeat): \(previous)
            Previous outcome: \(result)
            Current request: \(current)
            """
    }

    public mutating func finished(_ text: String, awaitingAnswer: Bool = false) {
        self.awaitingAnswer = awaitingAnswer
        result = String(text.prefix(2000))
    }
}
