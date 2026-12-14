import Foundation
import MorseContext
import MorseCore
import MorseInsert
import MorseOverlay

extension AppModel {
    /// Draws this answer's marks over the window Morse looked at, while it stays in front,
    /// where it was, and clear of passwords (ADR 0028).
    func markStage(for look: ScreenReader.Observation) -> MarkStage? {
        let window = look.window
        guard window.isCurrent else { return nil }
        boardOverlay.target = nil
        pageOverlay.target = nil
        let stage = MarkStage(
            canvas: overlay, window: look.screen.window,
            windowNow: { ScreenReader.windowFrame(pid: window.pid) },
            allowed: {
                let now = FrontApp.current()
                guard window.isCurrent else { return false }
                return ScreenPrivacy.verdict(
                    front: now, secureInput: SecureInput.isSecret(front: now), passwordField: FocusedField.isPassword())
                    == .look
            })
        stage.onTarget = { [weak self] rect in
            self?.boardOverlay.target = rect
            self?.pageOverlay.target = rect
            self?.guidance.panel.makeRoom(for: rect)
        }
        guidance.watchScroll(stage)
        return stage
    }

    /// A new picture for this answer, over the middle of the display the front window is on
    /// (ADR 0036). It shows the brain's words, never the screen, so unlike marks it doesn't
    /// need the window to stay put.
    func boardStage(over window: CGRect?, of front: FrontApp?) -> BoardStage {
        boardOverlay.window = window ?? front?.pid.flatMap { ScreenReader.windowFrame(pid: $0) }
        return BoardStage(canvas: boardOverlay)
    }

    /// The canvas for this answer, in the same place as the board (ADR 0036).
    func pageStage(over window: CGRect?, of front: FrontApp?) -> PageStage {
        pageOverlay.window = window ?? front?.pid.flatMap { ScreenReader.windowFrame(pid: $0) }
        return PageStage(canvas: pageOverlay)
    }
}
