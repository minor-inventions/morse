import MorseCore
import MorsePipeline
import MorseSpeech

/// Dictation's pause trials run only on takes the dictation key started, and stop counting
/// once a take switches to the assistant. Dictation itself doesn't know other starts exist.
extension PauseDictation {
    public init?(
        take: Int, start: Route.Start, tapped: Bool, secret: Bool, pipeline: Pipeline, context: Context,
        longPrompts: Bool = false, stopPhrase: Bool = false
    ) {
        guard start == .dictationKey else { return nil }
        self.init(
            take: take, tapped: tapped, secret: secret, pipeline: pipeline, context: context,
            longPrompts: longPrompts, stopPhrase: stopPhrase)
    }

    public func shouldStop(
        _ samples: [Float], take: Int, start: Route.Start, secret: Bool, pipeline: Pipeline
    ) -> Bool {
        start == .dictationKey && shouldStop(samples, take: take, secret: secret, pipeline: pipeline)
    }

    public func finalAudio(
        _ recorded: [Float], take: Int, start: Route.Start, secret: Bool,
        speech: any SpeechToText, context: Context, endedByVoice: Bool = false, trace: Trace = Trace()
    ) -> (samples: [Float], speech: any SpeechToText) {
        guard start == .dictationKey else { return (recorded, speech) }
        return finalAudio(
            recorded, take: take, secret: secret, speech: speech, context: context, endedByVoice: endedByVoice,
            trace: trace)
    }
}
