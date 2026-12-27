import Foundation
import MorseShell
import MorseVisuals

extension VisualPanel {
    func stopTour() {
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
        var plan = lesson ?? VisualLesson(revision: flow.revision, lines: scene.narration, selected: frame.focus)
        guard plan.seek(action, hidden: omittedSteps) else {
            lesson = nil
            frame.focus = nil
            return "No more visible steps."
        }
        lesson = plan
        stepsStarted += 1
        frame.focus = plan.index
        if scene.kind == .engine { value = Double(plan.index + 1) }
        let line = plan.lines[plan.index]
        frame.shot = VisualShot(index: plan.index, line: line)
        return line
    }

    func endLesson() {
        lesson = nil
        selectPart(nil)
    }
}
