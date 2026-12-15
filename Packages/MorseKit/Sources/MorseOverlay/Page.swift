import Foundation
import MorseCore

/// The canvas stage (docs/adr/0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md): a
/// page a strong cloud brain writes in HTML while Morse talks. The panel opens the moment the
/// brain names it, with its title and a loading state; Morse speaks an intro while the page is
/// written; the page streams in top to bottom; later sentences light up its parts.
@MainActor
public protocol Page: AnyObject, Sendable {
    /// The brain opened the canvas: the panel shows now, with the title and a loading state.
    func open(_ title: String)
    /// More of the page, as written.
    func write(_ html: String)
    /// A sentence started that lights up the parts marked `data-step="n"`.
    func light(_ step: Int)
    /// Speaking is over: it leaves after `BoardMotion.linger`.
    func finish()
    /// Stopped: it goes at once.
    func clear()
}

/// Where the page is shown: the sandboxed web panel, or a fake in tests.
@MainActor
public protocol PageCanvas: AnyObject {
    func open(_ title: String)
    /// The whole page so far: the canvas shows what's new.
    func show(_ html: String)
    func light(_ step: Int)
    /// It leaves the way it came.
    func fade()
    /// It's gone, now.
    func clear()
}

/// The rules for when the canvas shows and goes, like the board's: one an answer, leaves
/// `linger` after speaking ends, a stop clears it at once. While a conversation is open
/// (`holding`, ADR 0040) it stays after speaking; a later answer's sentences may light it, and
/// a later answer's own page replaces it. Writes are batched to at most one
/// update every `every`, so a fast stream doesn't redraw the page for every few characters.
@MainActor
public final class PageStage: Page {
    private let canvas: any PageCanvas
    private let linger: Duration
    private let every: Duration
    private let sleeper: any Sleeper
    private var leaving: Task<Void, Never>?
    private var pending: Task<Void, Never>?
    private var spoken = false
    public private(set) var opened = false
    public private(set) var steps: [Int] = []
    public private(set) var currentStep: Int?
    /// A conversation is open: speaking ending doesn't take the page away.
    public private(set) var holding = false
    /// The page so far, for tests.
    public private(set) var html = ""
    /// The most a page may be; anything past it is dropped.
    public static let longest = 200_000

    public init(
        canvas: any PageCanvas, linger: Duration = BoardMotion.linger, every: Duration = .milliseconds(100),
        sleeper: any Sleeper = .real
    ) {
        self.canvas = canvas
        self.linger = linger
        self.every = every
        self.sleeper = sleeper
    }

    public func open(_ title: String) {
        if opened, spoken {
            // A page from an earlier answer of the conversation: this one replaces it.
            leaving?.cancel()
            pending?.cancel()
            pending = nil
            html = ""
            opened = false
            canvas.clear()
        }
        guard !opened else { return }
        steps = []
        currentStep = nil
        opened = true
        spoken = false
        canvas.open(title)
    }

    public func write(_ html: String) {
        guard opened, self.html.count < Self.longest else { return }
        self.html += html.prefix(Self.longest - self.html.count)
        guard pending == nil else { return }
        let every = every
        let sleeper = sleeper
        pending = Task { [weak self] in
            try? await sleeper.sleep(for: every)
            guard !Task.isCancelled, let self else { return }
            self.pending = nil
            self.canvas.show(self.html)
        }
    }

    public func light(_ step: Int) {
        guard opened else { return }
        flush()
        if !steps.contains(step), steps.count < 32 { steps.append(step) }
        currentStep = steps.firstIndex(of: step)
        canvas.light(step)
    }

    /// Replay only steps the voice already reached, through the trusted page shell.
    public func revisit(_ index: Int) {
        guard holding, opened, spoken, steps.indices.contains(index) else { return }
        currentStep = index
        canvas.light(steps[index])
    }

    public func finish() {
        spoken = true
        leaving?.cancel()
        guard opened, !holding else { return flush() }
        flush()
        let linger = linger
        let sleeper = sleeper
        leaving = Task { [weak self] in
            try? await sleeper.sleep(for: linger)
            guard !Task.isCancelled, let self else { return }
            self.opened = false
            self.canvas.fade()
        }
    }

    public func clear() {
        leaving?.cancel()
        pending?.cancel()
        leaving = nil
        pending = nil
        opened = false
        steps = []
        currentStep = nil
        html = ""
        canvas.clear()
    }

    /// Stays up after speaking until `release()`.
    public func hold() { holding = true }

    /// The conversation is over: the page leaves `linger` after speaking, as alone.
    public func release() {
        holding = false
        if spoken { finish() }
    }

    /// Shows what's been written now, rather than at the next batch.
    private func flush() {
        guard pending != nil else { return }
        pending?.cancel()
        pending = nil
        canvas.show(html)
    }
}
