import Foundation
import MorseShell
import MorseVisuals

extension VisualPanel {
    func stopTour() {
        guard let tour else { return }
        self.tour = nil
        tour.cancel()
        frame.shot = nil
    }

    var omittedSteps: Set<Int> {
        frame.edits.hidden.union(frame.interaction.hidden)
    }

    func prepareLesson(_ action: VisualLesson.Command) -> String {
        guard let flow = current, let scene = flow.scene, !scene.narration.isEmpty else {
            return "This drawing has no stage descriptions."
        }
        cue = UUID()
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
        startTour(plan, flow: flow, scene: scene)
        return plan.lines.indices.filter { $0 >= plan.index && !omittedSteps.contains($0) }
            .map { plan.lines[$0] }.joined(separator: "\n")
    }

    private func startTour(_ initial: VisualLesson, flow: Flow, scene: Scene) {
        let token = cue
        let omitted = omittedSteps
        tour = Task { [weak self] in
            var plan = initial
            repeat {
                let index = plan.index, line = plan.lines[index]
                guard let self, !Task.isCancelled, self.cue == token,
                    self.current?.revision == flow.revision
                else { return }
                self.lesson = plan
                let shot = VisualShot(index: index, line: line)
                if scene.kind == .engine { self.value = Double(index + 1) }
                self.frame.focus = index
                self.frame.shot = shot
                // timing-ok: caption reading duration, interrupted by any user interaction.
                try? await Task.sleep(for: .seconds(shot.duration))
                guard !Task.isCancelled, self.cue == token else { return }
            } while plan.seek(.next, hidden: omitted)
            guard let self, !Task.isCancelled, self.cue == token else { return }
            self.lesson = nil
            self.frame.shot = nil
            self.frame.focus = nil
            self.tour = nil
        }
    }
}
