import Foundation

/// The wake word's model, shipped inside the app: nothing is downloaded, and nothing is
/// fetched while listening (docs/adr/0020-wake-word-in-the-app.md).
public struct WakeModel: Sendable, Equatable {
    /// The file's name without `.onnx`, as LiveKit names its scores: "hey_jarvis".
    public let name: String
    /// The phrase's words, lowercased, for cutting it off the text: ["hey", "jarvis"].
    public let phrase: [String]
    /// At or above this score the phrase was heard. LiveKit calibrates 0.5 to about
    /// 0.5 false wakes an hour on its own held-out speech.
    public let threshold: Float
    public let url: URL

    public init(name: String, phrase: [String], threshold: Float, url: URL) {
        self.name = name
        self.phrase = phrase
        self.threshold = threshold
        self.url = url
    }

    /// The phrase as the setting shows it: "Hey Jarvis".
    public var shown: String { phrase.map(\.capitalized).joined(separator: " ") }

    /// The model the app uses. Until "hey Morse" is trained (research/wake-word/livekit/),
    /// it's LiveKit's own "hey Jarvis", so the stage can be built and tested; the setting
    /// stays behind a test switch until Savi's voice test passes.
    public static let bundled = WakeModel(
        name: "hey_jarvis", phrase: ["hey", "jarvis"], threshold: 0.5,
        url: Bundle.module.url(forResource: "hey_jarvis", withExtension: "onnx", subdirectory: "WakeWord")!)
}
