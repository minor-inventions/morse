import Foundation
import MorseOverlay
import Synchronization

// What `AssistantTurn` shares between thinking and speaking: which sentence is playing,
// whether the turn was stopped, and the queue that hands the page to the canvas.

/// Which sentence is playing, and which marks made it on screen.
final class Playing: Sendable {
    private struct State {
        var current = 0
        var ended = false
        var drawn: [Int: Int] = [:]
        var draws: [Task<Void, Never>] = []
        var pieces = 0
        /// Each sentence as the history keeps it, and which ones started playing.
        var sentences: [Int: String] = [:]
        var started = Set<Int>()
    }
    private let state = Mutex(State())

    func started(_ index: Int) {
        state.withLock {
            $0.current = max($0.current, index)
            $0.started.insert(index)
        }
    }
    /// Sentence `index`, queued to play: its words and its board and canvas tags, no marks.
    func said(_ index: Int, _ sentence: MarkedSentences.Sentence) {
        let tags = sentence.visuals.map(\.written)
        let text = (tags + [sentence.text]).filter { !$0.isEmpty }.joined(separator: " ")
        state.withLock { $0.sentences[index] = text }
    }
    /// What the user heard: the sentences that started playing, in order (ADR 0040).
    var heard: String {
        state.withLock { state in
            state.started.sorted().compactMap { state.sentences[$0] }.filter { !$0.isEmpty }.joined(separator: " ")
        }
    }
    var allStarted: Bool { state.withLock { $0.started.count == $0.sentences.count } }
    func end() { state.withLock { $0.ended = true } }
    var isOver: Bool { state.withLock { $0.ended } }
    func addPieces(_ count: Int) { state.withLock { $0.pieces += count } }
    var pieces: Int { state.withLock { $0.pieces } }
    /// Sentence `index` may draw `count` marks: only while it's the one playing. Checked
    /// and recorded in one step, so `end()` can't slip between.
    func claim(_ index: Int, count: Int) -> Bool {
        state.withLock { state in
            guard !state.ended, state.current == index else { return false }
            state.drawn[index] = count
            return true
        }
    }
    func drawn(_ index: Int) -> Int { state.withLock { $0.drawn[index] ?? 0 } }
    func add(_ draw: Task<Void, Never>) { state.withLock { $0.draws.append(draw) } }
    /// Until every draw started so far has drawn or given up.
    func waitForDraws() async {
        for draw in state.withLock({ $0.draws }) { await draw.value }
    }
}

/// Set once the turn is stopped, so a mark already on its way is never drawn after.
final class Stopped: Sendable {
    private let flag = Mutex(false)
    var isSet: Bool { flag.withLock { $0 } }
    func set() { flag.withLock { $0 = true } }
}

/// Hands the page to the canvas in the order it was written, on the main actor.
final class PageFeed: Sendable {
    enum Event: Sendable {
        case open(String)
        case write(String)
        case light(Int)
        case finish
    }

    private let consumer: Task<Void, Never>?
    private let continuation: AsyncStream<Event>.Continuation?
    /// Set on a stop: what's still queued is never shown.
    private let stopped = Stopped()

    init(page: (any Page)?) {
        guard let page else {
            consumer = nil
            continuation = nil
            return
        }
        let (stream, continuation) = AsyncStream<Event>.makeStream()
        self.continuation = continuation
        let stopped = stopped
        consumer = Task { @MainActor in
            for await event in stream where !stopped.isSet {
                switch event {
                case .open(let title): page.open(title)
                case .write(let html): page.write(html)
                case .light(let step): page.light(step)
                case .finish: page.finish()
                }
            }
        }
    }

    func yield(_ event: Event) { continuation?.yield(event) }
    func finish() async {
        continuation?.finish()
        await consumer?.value
    }
    func stop() {
        stopped.set()
        continuation?.finish()
    }
}
