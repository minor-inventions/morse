import Foundation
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
    private let cursor = DriveCursor()
    private var feedback: Task<Void, Never>?
    private var cleared = ContinuousClock.now
    private let canvas = OverlayCanvas()
    private var stage: MarkStage?
    private var finishing = false

    func show(_ pointing: Pointing) {
        clear()
        guard let kind = MorseOverlay.Mark.Kind(rawValue: pointing.kind.rawValue) else { return }
        let placement = Placement(window: pointing.window, secrets: pointing.secrets, others: pointing.others)
        let mark = MorseOverlay.Mark(kind, text: pointing.text)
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
        placed.isSpot = pointing.isSpot
        stage.show([.draw(placed)])
    }

    /// The answer has left the pill: the mark lingers, then leaves.
    func finish() {
        guard let stage, !finishing else { return }
        finishing = true
        stage.finish()
    }

    /// Keep at most the newest drag sample while checking the front app.
    /// The takeover monitor and event posting never wait for Accessibility.
    func input(for session: AgentSession) -> DriveInput {
        let (stream, sink) = AsyncStream<DriveFeedback>.makeStream(bufferingPolicy: .bufferingNewest(1))
        feedback = Task { [weak self, weak session] in
            guard let session else { return }
            await DriveFeedback.listen(stream, session: session) { [weak self] sample in
                guard let self else { return }
                guard let sample, sample.posted > self.cleared, self.stage?.shown.isEmpty != false else {
                    return self.cursor.clear()
                }
                switch sample.kind {
                case .tap: self.cursor.show(at: sample.point, gesture: .tap)
                case .drag: self.cursor.show(at: sample.point, gesture: .drag)
                case .drop: self.cursor.show(at: sample.point, gesture: .drop)
                }
            }
        }
        return DriveInput { sink.yield($0) }
    }

    func update(_ phase: AgentSession.Phase) {
        switch phase {
        case .failed, .stopped, .listening: end()
        case .confirming: clear()
        case .idle: stopFeedback()
        default: break
        }
    }

    private func stopFeedback() {
        feedback?.cancel()
        feedback = nil
        cursor.clear()
    }

    /// End the listener only when its request actually ends.
    func end() {
        stopFeedback()
        clearMark()
    }

    /// The first Esc can lapse. Clear the drawing and any sample still awaiting
    /// its privacy check, keeping the same listener for subsequent gestures.
    func clear() {
        cleared = .now
        cursor.clear()
        clearMark()
    }

    private func clearMark() {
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
