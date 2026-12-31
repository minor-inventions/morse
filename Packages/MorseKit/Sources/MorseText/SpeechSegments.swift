import MorseTextCore

/// One track's rolling loudness window. Only levels cross the boundary, never audio samples.
package struct SpeechSegments: Sendable {
    package static let frame = Int(morse_text_frame())
    package static let speech = morse_text_speech_threshold()

    private var levels = [Float](repeating: 0, count: Int(morse_text_segment_window()))
    private var state = [UInt64](repeating: 0, count: 5)

    package init() {}

    /// Pass nil at the end of the track to flush any remaining speech.
    package mutating func next(_ level: Float?) -> Range<Int>? {
        let result = morse_text_segment(level ?? 0, level == nil ? 1 : 0, &levels, levels.count, &state, state.count)
        guard result == 2 else { return nil }
        return Int(state[3])..<Int(state[4])
    }
}
