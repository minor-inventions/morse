import Foundation
import MorseCore
import MorseModels
import MorseSpeech
import Testing

/// Only fixed, synthetic examples. MORSE_TEXT_STORE can point at an isolated download cache.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_TEXT"] == "1"), .serialized)
@MainActor struct LiveLocalTextTests {
    @Test func apple() async throws {
        try #require(LocalTextModel.appleAvailable)
        try await exercise(.apple, engine: nil)
    }

    @Test func qwen() async throws {
        let store = ProcessInfo.processInfo.environment["MORSE_TEXT_STORE"].map { URL(fileURLWithPath: $0) }
        let engine = DownloadedText(store: store ?? CohereSpeech.store)
        if !engine.isInstalled { try await engine.download { _ in } }
        try await exercise(.qwen, engine: engine)
    }

    private func exercise(_ model: LocalTextModel, engine: (any LocalTextEngine)?) async throws {
        let fixture = ProviderFixture()
        let providers = ProviderSettings(defaults: fixture.defaults, keys: fixture.keys, localText: engine)
        try #require(providers.selectLocalCleanup(model))
        let cleanup = try #require(providers.cleanup.forDictation)
        let preparing = ContinuousClock.now
        await providers.cleanup.prewarmLocal()
        print("\(model.name) preparation \(preparing.duration(to: .now))")
        for input in [
            "um please please move the meeting to Monday",
            "meet me at 3 no at 4",
            "don't send the 12 files",
            "what is the capital of France",
            "open AppModel.swift and um check the diff",
            "move the reservation from Monday to Friday",
            "send the package to Rita sorry to Sara",
            "the price is 15 no it's 50 dollars",
        ] {
            let start = ContinuousClock.now
            let output = try await cleanup.clean(input)
            let kept = MeaningGuard.change(from: input, to: output) == nil
            print("\(model.name) \(start.duration(to: .now)) guard=\(kept) | \(output)")
            #expect(!output.isEmpty && kept)
        }
    }
}
