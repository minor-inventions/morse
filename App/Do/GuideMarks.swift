import MorseContext
import MorseDo
import MorseOverlay

/// Guide mode on screen: the mark a how-to answer shows the way with, drawn by MorseOverlay,
/// one at a time (a new one replaces the last). It follows its window, and goes at once when
/// the window changes size or closes, or a password or another app comes to the front. It
/// leaves `MarkMotion.linger` after the answer has left the pill; a new request, a stop or
/// Esc clears it at once.
@MainActor
final class GuideMarks {
    let cursor = DriveCursor()
    private let canvas = OverlayCanvas()
    private var stage: MarkStage?
    private var finishing = false

    func show(_ pointing: Pointing) {
        end()
        guard let kind = MorseOverlay.Mark.Kind(rawValue: pointing.kind.rawValue) else { return }
        let placement = Placement(window: pointing.window, secrets: pointing.secrets, others: pointing.others)
        let mark = MorseOverlay.Mark(kind, text: pointing.readingLabel ?? pointing.text)
        guard case .draw(var placed) = placement.place(mark, on: pointing.rect) else {
            return
        }
        let pid = pointing.pid
        let stage = MarkStage(
            canvas: canvas, window: pointing.window,
            windowNow: { pid.flatMap(ScreenReader.windowFrame(pid:)) },
            allowed: { Self.allowed(over: pid) })
        self.stage = stage
        placed.assisted = true
        stage.show([.draw(placed)])
    }

    /// The answer has left the pill: the mark lingers, then leaves.
    func finish() {
        guard let stage, !finishing else { return }
        finishing = true
        stage.finish()
    }

    /// Everything goes now.
    func end() {
        cursor.clear()
        clearMark()
    }

    func clearMark() {
        stage?.end()
        stage = nil
        finishing = false
    }

    /// A mark stays only over its own app, in front, with no password showing.
    private static func allowed(over pid: Int32?) -> Bool {
        guard !MacObserver.passwordInFront() else { return false }
        guard let pid else { return true }
        return FrontApp.current()?.pid == pid
    }
}
