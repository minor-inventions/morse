import MorseCore

/// A short burst after a gap, heard twice. The first decode hears the command
/// alone. The second gets the whole context, including quotes and punctuation.
struct PauseStop: Sendable {
    private var checkedThrough = 0
    private var candidate: (audio: [Float], hadSpeech: Bool)?
    private var confirmed: (audio: [Float], body: String)?

    var checkingCommand: Bool { candidate != nil || confirmed != nil }

    mutating func observe(_ samples: [Float], end: Int, speech: any LocalPauseSpeech, words: WordList) async {
        if let candidate, end <= checkedThrough {
            guard samples.count >= candidate.audio.count + Audio.sampleRate * 4 / 10 else { return }
            self.candidate = nil
            guard samples.starts(with: candidate.audio), Audio.loudness(samples) >= Audio.silence,
                let text = try? await speech.transcribe(samples, words: words), !Task.isCancelled,
                let body = Self.body(of: text), candidate.hadSpeech == !body.isEmpty
            else { return }
            confirmed = (samples, body)
            return
        }
        guard end > checkedThrough else { return }
        checkedThrough = end
        candidate = nil
        confirmed = nil
        guard let start = Self.burstStart(in: samples, end: end) else { return }
        let burst = Array(samples[start...])
        guard Audio.loudness(burst) >= Audio.silence,
            let heard = try? await speech.transcribe(burst, words: words), !Task.isCancelled,
            Self.body(of: heard) == ""
        else { return }
        candidate = (samples, PauseDictation.speechEnd(in: samples[..<start]) != nil)
    }

    func result(in samples: [Float]) -> String? {
        guard let confirmed, samples.starts(with: confirmed.audio),
            PauseDictation.speechEnd(in: samples[confirmed.audio.count...]) == nil
        else { return nil }
        return confirmed.body
    }

    /// At most two seconds of speech with a 300 ms gap before it, or at the start of the take.
    private static func burstStart(in samples: [Float], end: Int) -> Int? {
        let frame = Audio.sampleRate / 50
        let gap = Audio.sampleRate * 3 / 10
        let limit = 2 * Audio.sampleRate
        var start = end
        for index in stride(from: end - frame, through: max(0, end - limit - gap), by: -frame) {
            if Audio.loudness(Array(samples[index..<(index + frame)])) >= Audio.silence {
                start = index
            } else if start - index >= gap {
                break
            }
        }
        guard (Audio.shortest...limit).contains(end - start) else { return nil }
        return start
    }

    /// Only a sentence of its own. Keep the preceding sentence exactly as heard.
    private static func body(of text: String) -> String? {
        let command = "stop dictation"
        let sentence = text.last == "." || text.last == "!" ? text.dropLast() : text[...]
        guard sentence.suffix(command.count).lowercased() == command else { return nil }
        let before = sentence.dropLast(command.count)
        if before.isEmpty { return "" }
        guard before.last == " ", let last = before.dropLast().last, ".!?".contains(last),
            !before.contains(where: { "\"“‘«`".contains($0) }),
            !before.split(separator: " ").contains(where: { $0.first == "'" })
        else { return nil }
        return String(before.dropLast())
    }
}
