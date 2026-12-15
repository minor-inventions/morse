import CoreGraphics
import MorseCore

/// The drawing stage of the assistant (docs/adr/0023-the-assistant-is-a-chain-of-replaceable-stages-i.md,
/// docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md): what `AssistantTurn`
/// tells as the answer is spoken. v2 points at the real screen (`MarkStage`); v3's
/// whiteboard is another `Drawing`, or another `Canvas` behind this one.
@MainActor
public protocol Drawing: AnyObject, Sendable {
    /// A sentence started playing: these are its marks, already checked (`Placement`).
    func show(_ marks: [Placement.Result])
    /// Speaking is over: marks leave after `MarkMotion.linger`.
    func finish()
    /// Stopped: everything goes at once.
    func clear()
}

/// Where marks are drawn: the overlay on the real screen, or a fake in tests.
@MainActor
public protocol Canvas: AnyObject {
    /// New marks come in; whatever was there leaves.
    func draw(_ marks: [Placed])
    /// Everything leaves, the way it came.
    func fade()
    /// Everything is gone, now.
    func clear()
}

/// The rules for when marks appear and go (ADR 0028): at most one per sentence, a new one
/// replaces the last, all leave `linger` after speaking ends, a stop clears at once. Just
/// before each one is drawn, the window is checked again: if it moved, the mark follows;
/// if it changed size, went away, or a password came up, nothing is drawn.
@MainActor
public final class MarkStage: Drawing {
    private let canvas: any Canvas
    /// The window's frame when Morse looked.
    private let window: CGRect?
    /// The same window's frame now, read again before each mark.
    private let windowNow: @MainActor () -> CGRect?
    /// False once the screen mustn't be drawn on: a password field or password manager
    /// came to the front.
    private let allowed: @MainActor () -> Bool
    /// Only a mark that passed every check may move an explanation out of its way.
    public var onTarget: (@MainActor (CGRect) -> Void)?
    private let linger: Duration
    private let sleeper: any Sleeper
    private var leaving: Task<Void, Never>?
    private var watching: Task<Void, Never>?
    /// How often a mark on screen checks it still may be.
    private let check: Duration
    /// Speaking has ended: a mark still on its way is drawn, then leaves on time too.
    private var spoken = false
    private var holding = false
    private var invalidated = false
    private var original: Placed?
    private var shownAt: CGRect?
    /// What's on screen now, for tests.
    public private(set) var shown: [Placed] = []

    public init(
        canvas: any Canvas, window: CGRect?, windowNow: @escaping @MainActor () -> CGRect?,
        allowed: @escaping @MainActor () -> Bool, linger: Duration = MarkMotion.linger,
        check: Duration = .milliseconds(250), sleeper: any Sleeper = .real
    ) {
        self.check = check
        self.sleeper = sleeper
        self.canvas = canvas
        self.window = window
        self.windowNow = windowNow
        self.allowed = allowed
        self.linger = linger
    }

    public func show(_ marks: [Placement.Result]) {
        guard !invalidated, !marks.isEmpty else { return }
        leaving?.cancel()
        guard allowed() else { return clear() }
        if marks.contains(.clear), !shown.isEmpty {
            shown = []
            canvas.fade()
        }
        // One mark per sentence: the first that can still be drawn.
        let now = window == nil ? nil : windowNow()
        var replaced = false
        for case .draw(let placed) in marks {
            guard draw(placed, at: now) else { continue }
            original = placed
            replaced = true
            watch()
            break
        }
        if !replaced, !shown.isEmpty { clear() }
        // Speaking already ended: whatever is up still leaves on time.
        if spoken { finish() }
    }

    /// While marks are up, checks a few times a second that they still may be: a password
    /// field or password manager coming up, or another app coming to the front, clears them.
    private func watch() {
        guard watching == nil else { return }
        let every = check
        let sleeper = sleeper
        watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await sleeper.sleep(for: every)
                guard !Task.isCancelled, let self, !self.shown.isEmpty else { break }
                guard self.allowed() else { return self.clear() }
                self.followWindow()
            }
            if !Task.isCancelled { self?.watching = nil }
        }
    }

    private func followWindow() {
        guard let original, window != nil else { return }
        let now = windowNow()
        if shownAt != now, !draw(original, at: now) { clear() }
    }

    /// Always compare against the capture, even when resizing a point at a time.
    private func draw(_ source: Placed, at now: CGRect?) -> Bool {
        guard let next = Placement.follow(source.rect, from: window, to: now) else { return false }
        var placed = source
        let dx = next.minX - source.rect.minX
        let dy = next.minY - source.rect.minY
        placed.avoid = source.avoid.map { $0.offsetBy(dx: dx, dy: dy) }
        placed.rect = next
        shownAt = now
        shown = [placed]
        onTarget?(next)
        canvas.draw(shown)
        return true
    }

    /// Give the user time to act on a guide. Privacy checks keep running.
    public func hold() {
        holding = true
        leaving?.cancel()
    }

    /// Scrolling changes coordinates inside the window without moving the window.
    /// No later sentence based on this snapshot can safely restore those marks.
    public func invalidate() {
        invalidated = true
        clear()
    }

    public func finish() {
        spoken = true
        leaving?.cancel()
        guard !holding, !shown.isEmpty else { return }
        let linger = linger
        let sleeper = sleeper
        leaving = Task { [weak self] in
            try? await sleeper.sleep(for: linger)
            guard !Task.isCancelled, let self else { return }
            self.shown = []
            self.canvas.fade()
        }
    }

    public func clear() {
        leaving?.cancel()
        leaving = nil
        watching?.cancel()
        watching = nil
        shown = []
        canvas.clear()
    }
}
