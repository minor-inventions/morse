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
    /// An answer in the same conversation points with marks instead: the board leaves the
    /// way it came, now (ADR 0040).
    func fade()
}

extension Board {
    public func fade() { clear() }
}

/// Where the board is drawn: a panel over the front window's display, the film, or a fake
/// in tests. The canvas stamps the time each new step arrives and animates from there.
@MainActor
public protocol BoardCanvas: AnyObject {
    /// The board as it is now, one step more than last time.
    func show(_ layout: BoardLayout)
    /// Already shown to the user. Present it immediately, without another entrance.
    func replay(_ layout: BoardLayout)
    /// It leaves the way it came.
    func fade()
    /// It's gone, now.
    func clear()
}

extension BoardCanvas {
    public func replay(_ layout: BoardLayout) { show(layout) }
}

/// The rules for when the board appears and goes: it appears with its first piece (a
/// `[[board]]` tag alone shows nothing), grows a step per sentence, leaves `linger` after
/// speaking ends, and a stop clears it at once. One board an answer. While a conversation is
/// open (`holding`, ADR 0040) it stays after speaking, the next answer's pieces add to it, and
/// a new `[[board]]` replaces it; it leaves `linger` after `release()`.
@MainActor
public final class BoardStage: Board {
    private let canvas: any BoardCanvas
    private let linger: Duration
    private var leaving: Task<Void, Never>?
    /// Speaking has ended: a step still on its way is drawn, then leaves on time too.
    private var spoken = false
    /// What's on the board, for tests.
    public private(set) var layout: BoardLayout?
    private var frames: [BoardLayout] = []
    public var stepCount: Int { frames.count }
    public private(set) var currentStep: Int?
    /// A conversation is open: speaking ending doesn't take the board away.
    public private(set) var holding = false

    public init(canvas: any BoardCanvas, linger: Duration = BoardMotion.linger) {
        self.canvas = canvas
        self.linger = linger
    }

    public func show(_ step: Visual.Step) {
        if step.fresh { layout = nil }
        if layout == nil {
            frames = []
            currentStep = nil
            guard step.pieces.contains(where: \.visible) else { return }
            layout = BoardLayout(kind: step.kind, title: step.title, unit: step.unit)
        }
        guard var board = layout, board.kind == step.kind else { return }
        leaving?.cancel()
        board.add(step.pieces)
        layout = board
        if frames.count == 32 { frames.removeFirst() }
        frames.append(board)
        currentStep = frames.count - 1
        canvas.show(board)
        if spoken { finish() }
    }

    public func revisit(_ index: Int) {
        guard holding, spoken, frames.indices.contains(index) else { return }
        currentStep = index
        canvas.replay(frames[index])
    }

    public func finish() {
        spoken = true
        leaving?.cancel()
        guard layout != nil, !holding else { return }
        let linger = linger
        leaving = Task { [weak self] in
            try? await Task.sleep(for: linger)
            guard !Task.isCancelled, let self else { return }
            self.layout = nil
            self.frames = []
            self.currentStep = nil
            self.canvas.fade()
        }
    }

    public func clear() {
        leaving?.cancel()
        leaving = nil
        layout = nil
        frames = []
        currentStep = nil
        canvas.clear()
    }

    public func fade() {
        leaving?.cancel()
        leaving = nil
        guard layout != nil else { return }
        layout = nil
        frames = []
        currentStep = nil
        canvas.fade()
    }

    /// Stays up after speaking until `release()`.
    public func hold() { holding = true }

    /// The conversation is over: the board leaves `linger` after speaking, as alone.
    public func release() {
        holding = false
        if spoken { finish() }
    }
}
