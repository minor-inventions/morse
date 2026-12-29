import Foundation
import FoundationModels

extension LocalTextModel {
    public static var appleAvailable: Bool {
        guard #available(macOS 26, *) else { return false }
        return SystemLanguageModel.default.availability == .available
    }

    package static func appleEngine(instructions: String) -> (any LocalTextEngine)? {
        guard #available(macOS 26, *), appleAvailable else { return nil }
        return AppleText(defaultInstructions: instructions)
    }
}

@available(macOS 26, *)
private actor AppleText: LocalTextEngine {
    private let defaultInstructions: String

    init(defaultInstructions: String) {
        self.defaultInstructions = defaultInstructions
    }

    nonisolated var isInstalled: Bool { LocalTextModel.appleAvailable }
    private var prepared: LanguageModelSession?

    func prewarm() {
        guard prepared == nil else { return }
        let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: defaultInstructions)
        session.prewarm()
        prepared = session
    }

    func generate(
        instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) throws -> Void
    ) async throws {
        try Task.checkCancellation()
        // Consume the empty session once. Even overlapping jobs never share a transcript.
        let ready = instructions == defaultInstructions ? prepared : nil
        prepared = nil
        let session = ready ?? LanguageModelSession(model: SystemLanguageModel.default, instructions: instructions)
        #if compiler(>=6.4)
            let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: limit)
        #else
            let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: limit)
        #endif
        let result = try await session.respond(to: prompt, options: options)
        try Task.checkCancellation()
        try receive(result.content)
    }
}
