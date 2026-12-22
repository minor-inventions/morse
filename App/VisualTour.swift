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

    var omittedSteps: Set<Int> {
        frame.edits.hidden.union(frame.interaction.hidden)
    }

    func prepareLesson(_ action: VisualLesson.Command) -> String {
        guard let flow = current, let scene = flow.scene, !scene.narration.isEmpty else {
            return "This drawing has no stage descriptions."
        }
        cue = UUID()
        pendingLesson = nil
        askingWhy = false
        frame.explanation = nil
        if action == .pause { return "Lesson paused." }
        var plan = lesson ?? VisualLesson(revision: flow.revision, lines: scene.narration)
        guard plan.seek(action, hidden: omittedSteps) else {
            lesson = nil
            frame.focus = nil
            return "No more visible steps."
        }
        lesson = plan
        frame.focus = plan.index
        if scene.kind == .engine { value = Double(plan.index + 1) }
        let response = plan.lines.indices.filter { $0 >= plan.index && !omittedSteps.contains($0) }
            .map { plan.lines[$0] }.joined(separator: "\n")
        pendingLesson = (cue, response)
        return response
    }

    /// Use the current revision's checked notes. A cue change invalidates
    /// pending synthesis as well as playback, even in an inline drawing.
    func startTour(voice: (any TextToSpeech)?, output: any AudioOutput = Speaker()) {
        pendingLesson = nil
        guard let flow = current, let scene = flow.scene, scene.kind != .art, !scene.narration.isEmpty else { return }
        stopTour()
        var plan = lesson ?? VisualLesson(revision: flow.revision, lines: scene.narration)
        guard plan.revision == flow.revision, plan.seek(.resume, hidden: omittedSteps) else { return }
        lesson = plan
        let token = cue
        let omitted = omittedSteps
        tourOutput = voice == nil ? nil : output
        tour = Task { [weak self] in
            repeat {
                let index = plan.index, line = plan.lines[index]
                guard !Task.isCancelled, self?.cue == token else { return }
                let audio = try? await voice?.speak(line)
                guard let self, !Task.isCancelled, self.cue == token,
                    self.current?.revision == flow.revision
                else { return }
                self.lesson = plan
                var seconds: Double?
                if let audio, audio.seconds > 0 {
                    do {
                        try await output.play(audio)
                        seconds = audio.seconds
                    } catch { seconds = nil }
                }
                guard !Task.isCancelled, self.cue == token else { return }
                let shot = VisualShot(index: index, line: line, audioSeconds: seconds)
                if scene.kind == .engine { self.value = Double(index + 1) }
                self.frame.focus = index
                self.frame.shot = shot
                if seconds != nil {
                    await output.drain()
                } else {
                    // timing-ok: caption reading duration, interrupted by any user interaction.
                    try? await Task.sleep(for: .seconds(shot.duration))
                }
                guard !Task.isCancelled, self.cue == token else { return }
            } while plan.seek(.next, hidden: omitted)
            guard let self, !Task.isCancelled, self.cue == token else { return }
            self.lesson = nil
            self.frame.shot = nil
            self.frame.focus = nil
            self.tourOutput = nil
            self.tour = nil
        }
    }
}
