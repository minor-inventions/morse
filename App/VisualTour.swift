import Foundation
import MorseShell

extension VisualPanel {
    func stopTour() {
        guard let tour else { return }
        self.tour = nil
        tour.cancel()
        frame.shot = nil
    }

    /// Each caption and its highlight advance together until the user interacts.
    func startTour() {
        guard let flow = current, let scene = flow.scene,
            !scene.narration.isEmpty
        else { return }
        resetView()
        if scene.kind == .engine { value = 1 }
        frame.focus = 0
        let token = cue
        tour = Task { [weak self] in
            for (index, line) in scene.narration.enumerated() {
                guard let self, !Task.isCancelled, self.cue == token,
                    self.current?.revision == flow.revision
                else { return }
                let shot = VisualShot(index: index, line: line)
                if scene.kind == .engine { self.value = Double(index + 1) }
                self.frame.focus = index
                self.frame.shot = shot
                // timing-ok: caption reading duration, interrupted by any user interaction.
                try? await Task.sleep(for: .seconds(shot.duration))
            }
            guard let self, !Task.isCancelled, self.cue == token else { return }
            self.frame.shot = nil
            self.frame.focus = nil
            self.tour = nil
        }
    }
}
