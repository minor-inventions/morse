/// Takes Morse's own voice out of what the mic heard, given what Morse played
/// (docs/adr/0044-morse-cancels-its-own-echo-with-an-on-mac-model.md). Here, in MorseCore,
/// so `MorseAudio` can run one without importing the model's library: the model is
/// `LocalVqeCanceller` in MorseSpeech; tests use fakes.
public protocol EchoCancelling: AnyObject, Sendable {
    /// `mic` and `reference` (what played at the same moments) are 16 kHz mono and the same
    /// length, in any amount. Returns the mic without Morse's voice, as it's ready: in order,
    /// sample for sample with the mic, but up to a call behind it. Called one at a time.
    func cancel(mic: [Float], reference: [Float]) async throws -> [Float]
}
