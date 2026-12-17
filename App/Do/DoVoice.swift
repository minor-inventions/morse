import Foundation
import MorseVoice
import Observation

/// Reads the assistant's words aloud with the voice on this Mac, one line after another, in
/// order. Nothing leaves the Mac for it.
@MainActor
@Observable
final class DoVoice {
    /// A line is being read, or waits its turn.
    private(set) var speaking = false
    @ObservationIgnored private var speaker: Speaker?
    /// The line being read, then the next.
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var latest = UUID()

    /// Reads `line` after whatever it's reading now.
    func speak(_ line: String, with voice: any TextToSpeech) {
        let speaker = self.speaker ?? Speaker()
        self.speaker = speaker
        speaking = true
        let before = reading
        let id = UUID()
        latest = id
        reading = Task { [weak self] in
            await before?.value
            guard !Task.isCancelled, self?.speaker === speaker else { return }
            if let audio = try? await voice.speak(line), !Task.isCancelled, self?.speaker === speaker {
                try? await speaker.play(audio)
                await speaker.drain()
            }
            // Done speaking once the newest line has played.
            guard let self, !Task.isCancelled, self.speaker === speaker, latest == id else { return }
            self.speaker = nil
            speaking = false
        }
    }

    /// Stops reading at once.
    func quiet() {
        reading?.cancel()
        reading = nil
        let speaker = self.speaker
        self.speaker = nil
        speaking = false
        if let speaker { Task { await speaker.stop() } }
    }
}
