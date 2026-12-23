import MLX
import MLXLMCommon

/// Instructions one loaded model has already read, kept so each request reads only its own text.
/// Holds the instructions only: every request writes into its own copy, so nothing said is kept.
final class PromptPrefix: @unchecked Sendable {
    // @unchecked: `saved` is touched only inside one container's `perform`, which runs one caller at a time.
    private var saved: (instructions: String, tokens: [Int], cache: [any KVCache])?

    func read(_ instructions: String, with model: ModelContainer) async throws {
        try await model.perform { context in
            guard self.saved?.instructions != instructions else { return }
            // Where two different messages part is where the fixed text ends, whatever the template.
            let one = try await Self.tokens(instructions, "a", context)
            let two = try await Self.tokens(instructions, "b", context)
            let tokens = zip(one, two).prefix { $0 == $1 }.map(\.0)
            guard !tokens.isEmpty else { return }
            let cache = try context.model.newCache(parameters: nil)
            _ = context.model(MLXArray(tokens)[.newAxis], cache: cache)
            eval(cache.flatMap(\.state))
            self.saved = (instructions, tokens, cache)
        }
    }

    func generate(
        instructions: String?, prompt: String, parameters: GenerateParameters, with model: ModelContainer
    ) async throws -> AsyncStream<Generation> {
        try await model.perform { context in
            let tokens = try await Self.tokens(instructions, prompt, context)
            guard let saved = self.saved, saved.instructions == instructions,
                tokens.count > saved.tokens.count, tokens.starts(with: saved.tokens)
            else {
                return try MLXLMCommon.generate(
                    input: LMInput(tokens: MLXArray(tokens)), parameters: parameters.leavingLastToken(of: tokens.count),
                    context: context)
            }
            return try MLXLMCommon.generate(
                input: LMInput(tokens: MLXArray(Array(tokens[saved.tokens.count...]))),
                cache: saved.cache.map { $0.copy() },
                parameters: parameters.leavingLastToken(of: tokens.count - saved.tokens.count), context: context)
        }
    }

    private static func tokens(_ instructions: String?, _ prompt: String, _ context: ModelContext) async throws -> [Int]
    {
        let system = instructions.map { [Chat.Message.system($0)] } ?? []
        let input = try await context.processor.prepare(input: UserInput(chat: system + [.user(prompt)]))
        return input.text.tokens.asArray(Int.self)
    }
}

extension GenerateParameters {
    /// MLX runs a Gemma 4 prompt that fits one chunk through every layer and scores the whole
    /// vocabulary at each token, though only the last token's scores are used. Two chunks, the last of one
    /// token, skip that.
    fileprivate func leavingLastToken(of count: Int) -> Self {
        var parameters = self
        parameters.prefill.stepSize = min(PrefillParameters.defaultStepSize, max(1, count - 1))
        return parameters
    }
}
