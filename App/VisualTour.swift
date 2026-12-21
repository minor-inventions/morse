import Foundation
import MorseShell
import MorseVoice

extension VisualPanel {
    func stopTour() {
        guard let tour else { return }
        self.tour = nil
        tour.cancel()
        frame.shot = nil
        if let output = tourOutput { Task { await output.stop() } }
        tourOutput = nil
    }

    /// Use the current revision's checked notes. A cue change invalidates
    /// pending synthesis as well as playback, even in an inline drawing.
    func startTour(voice: (any TextToSpeech)?, output: any AudioOutput = Speaker()) {
        guard let flow = current, let scene = flow.scene, scene.program != nil,
            !scene.narration.isEmpty
        else { return }
        resetView()
        let token = cue
        tourOutput = voice == nil ? nil : output
        tour = Task { [weak self] in
            for (index, line) in scene.narration.enumerated() {
                guard !Task.isCancelled else { return }
                let audio = try? await voice?.speak(line)
                guard let self, !Task.isCancelled, self.cue == token,
                    self.current?.revision == flow.revision
                else { return }
                var seconds: Double?
                if let audio, audio.seconds > 0 {
                    do {
                        try await output.play(audio)
                        seconds = audio.seconds
                    } catch { seconds = nil }
                }
                guard !Task.isCancelled, self.cue == token else { return }
                let shot = VisualShot(index: index, line: line, audioSeconds: seconds)
                self.frame.focus = index
                self.frame.shot = shot
                if seconds != nil {
                    await output.drain()
                } else {
                    // timing-ok: caption reading duration, interrupted by any user interaction.
                    try? await Task.sleep(for: .seconds(shot.duration))
                }
            }
            guard let self, !Task.isCancelled, self.cue == token else { return }
            self.frame.shot = nil
            self.frame.focus = nil
            self.tourOutput = nil
            self.tour = nil
        }
    }
}
