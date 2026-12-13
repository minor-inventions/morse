import Foundation

/// Only setup errors invalidate the saved model. A temporary transport failure leaves it selected.
protocol AgentSetupError: LocalizedError, Sendable {}

/// An installed agent handles its own account. Each question gets an independent session.
protocol SpokenAgent: Sendable {
    func ask(_ question: Question, model: String, receive: @escaping @Sendable (String) -> Void) async throws
}

struct AgentAssistant<Client: SpokenAgent>: Assistant {
    let name: String
    let client: Client

    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { output in
            let reading = Task {
                do {
                    try await client.ask(question, model: name) { output.yield($0) }
                    output.finish()
                } catch let error as any AgentSetupError {
                    output.finish(throwing: AssistantError.notSetUp(error.localizedDescription))
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { _ in reading.cancel() }
        }
    }
}

extension AssistantPrompt {
    /// Send only spoken exchanges. Skip screen content, tool results and capability prompts.
    static func spoken(_ question: Question) throws -> String {
        var prompt = ""
        if !question.history.isEmpty {
            let history = try JSONSerialization.data(withJSONObject: AssistantPrompt.history(question))
            prompt = "Earlier in this conversation:\n\(String(decoding: history, as: UTF8.self))\n\n"
        }
        return prompt + "Spoken question: \(question.text)"
    }
}
