import Foundation
import MorseModels

extension CleanupSettings {
    package func engine(for model: LocalTextModel) -> (any LocalTextEngine)? {
        switch model {
        case .apple:
            if let appleText { return appleText.isInstalled ? appleText : nil }
            appleText = LocalTextModel.makeAppleEngine()
            return appleText
        case .downloaded: return providers.downloadedEngine
        }
    }

    /// What the next dictation cleans up with: nil when the switch is off, so
    /// nothing is read from the Keychain and nothing is sent.
    public var forDictation: (any Cleanup)? {
        enabled ? makeCleanup() : nil
    }

    /// Prepare only the already-installed engine. No audio, transcript, key or request.
    /// Whether one is now ready.
    @discardableResult
    public func prewarmLocal() async -> Bool {
        guard enabled, source == .onDevice, let model = LocalTextModel(rawValue: model),
            let engine = engine(for: model)
        else { return false }
        await LocalCleanup(model: model, engine: engine).prewarm()
        return engine.isReady
    }

    /// The cleanup engine for the current choices, reading the key from the
    /// Keychain. When something's missing, an `Unavailable` that says what.
    public func makeCleanup(allowed: @escaping @MainActor @Sendable () -> Bool = { true }) -> any Cleanup {
        let model = model.trimmingCharacters(in: .whitespaces)
        if source == .onDevice {
            guard let model = LocalTextModel(rawValue: model), let engine = engine(for: model) else {
                return Unavailable(.localUnavailable)
            }
            return LocalCleanup(model: model, engine: engine)
        }
        if case .chatGPT(let id?) = source {
            guard !model.isEmpty else { return Unavailable(.noModel) }
            return ChatGPTCleanup(
                name: model, id: id, providers: providers, allowed: allowed)
        }
        guard let provider else { return Unavailable(.noKey) }
        switch provider.api {
        case .anthropicMessages:
            guard let model = provider.model(model) else { return Unavailable(.noModel) }
            guard let connection = anthropic(model) else { return Unavailable(.noKey) }
            return connection
        case .openAIChat:
            guard server != nil else { return Unavailable(.badAddress) }
            guard !model.isEmpty else { return Unavailable(.noModel) }
            guard let connection = chatCompletions(model: model, allowed: allowed) else {
                return Unavailable(.noKey)
            }
            return connection
        }
    }
}
