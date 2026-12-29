import FoundationModels

extension TaskIntent {
    @available(macOS 26, *)
    @Generable
    private struct Decision {
        @Guide(description: "Does the current request need the preceding conversation to make sense?")
        var needsPreviousTurn: Bool

        @Guide(description: "One intent for the current request", .anyOf(TaskIntent.allCases.map(\.rawValue)))
        var intent: String
    }

    static func appleDecision(instructions: String, prompt: String) async throws
        -> (intent: String, needsPreviousTurn: Bool)?
    {
        guard #available(macOS 26, *), SystemLanguageModel.default.availability == .available else { return nil }
        let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: instructions)
        #if compiler(>=6.4)
            let options = GenerationOptions(samplingMode: .greedy)
        #else
            let options = GenerationOptions(sampling: .greedy)
        #endif
        let response = try await session.respond(to: prompt, generating: Decision.self, options: options)
        return (response.content.intent, response.content.needsPreviousTurn)
    }
}
