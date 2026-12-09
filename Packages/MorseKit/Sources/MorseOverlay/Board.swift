import CoreGraphics
import MorseCore

/// The board stage of the assistant (docs/adr/0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md):
/// what `AssistantTurn` tells as the answer is spoken, beside `Drawing` for marks.
@MainActor
public protocol Board: AnyObject, Sendable {
    /// A sentence started playing: what it adds to the board, already checked (`Visual.Builder`).
    func show(_ step: Visual.Step)
    /// Speaking is over: the board leaves after `BoardMotion.linger`.
    func finish()
    /// Stopped: it goes at once.
    func clear()
}

/// Where the board is drawn: a panel over the front window's display, the film, or a fake
/// in tests. The canvas stamps the time each new step arrives and animates from there.
@MainActor
public protocol BoardCanvas: AnyObject {
    /// The board as it is now, one step more than last time.
    func show(_ layout: BoardLayout)
    /// It leaves the way it came.
    func fade()
    /// It's gone, now.
    func clear()
}

/// The rules for when the board appears and goes: it appears with its first piece (a
/// `[[board]]` tag alone shows nothing), grows a step per sentence, leaves `linger` after
/// speaking ends, and a stop clears it at once. One board an answer.
@MainActor
public final class BoardStage: Board {
    private let canvas: any BoardCanvas
    private let linger: Duration
    private var leaving: Task<Void, Never>?
    /// Speaking has ended: a step still on its way is drawn, then leaves on time too.
    private var spoken = false
    /// What's on the board, for tests.
    public private(set) var layout: BoardLayout?

    public init(canvas: any BoardCanvas, linger: Duration = BoardMotion.linger) {
        self.canvas = canvas
        self.linger = linger
    }

    public func show(_ step: Visual.Step) {
        if layout == nil {
            guard step.pieces.contains(where: \.visible) else { return }
            layout = BoardLayout(kind: step.kind, title: step.title, unit: step.unit)
        }
        guard var board = layout, board.kind == step.kind else { return }
        leaving?.cancel()
        board.add(step.pieces)
        layout = board
        canvas.show(board)
        if spoken { finish() }
    }

    public func finish() {
        spoken = true
        leaving?.cancel()
        guard layout != nil else { return }
        let linger = linger
        leaving = Task { [weak self] in
            try? await Task.sleep(for: linger)
            guard !Task.isCancelled, let self else { return }
            self.layout = nil
            self.canvas.fade()
        }
    }

    public func clear() {
        leaving?.cancel()
        leaving = nil
        layout = nil
        canvas.clear()
    }
}
