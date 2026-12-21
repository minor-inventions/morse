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
    func speak(_ line: String, with voice: any TextToSpeech, canvas: VisualPanel? = nil) {
        guard let canvas, let flow = canvas.current, let scene = flow.scene,
            scene.program == nil
                && (flow.summary == line
                    || (canvas.frame.focus == 0 && line == scene.narration.joined(separator: "\n")))
        else {
            enqueue(line, with: voice) { true }
            return
        }
        let cue = canvas.cue
        let lines = scene.narration.isEmpty ? [line] : scene.narration
        for (i, phrase) in lines.enumerated() {
            enqueue(phrase, with: voice) { [weak canvas] in
                guard let canvas, canvas.current?.revision == flow.revision, canvas.cue == cue else { return false }
                if scene.kind == .engine { canvas.value = Double(i + 1) }
                if !scene.narration.isEmpty { canvas.frame.focus = i }
                if i == 0 && scene.program == nil { canvas.frame.origin = .now }
                return true
            }
        }
    }

    private func enqueue(_ line: String, with voice: any TextToSpeech, start: @escaping @MainActor () -> Bool) {
        let speaker = self.speaker ?? Speaker()
        self.speaker = speaker
        speaking = true
        let before = reading
        let id = UUID()
        latest = id
        reading = Task { [weak self] in
            await before?.value
            guard !Task.isCancelled, self?.speaker === speaker else { return }
            if let audio = try? await voice.speak(line), !Task.isCancelled, self?.speaker === speaker, start() {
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
