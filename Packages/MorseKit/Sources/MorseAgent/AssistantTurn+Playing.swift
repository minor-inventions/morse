import Foundation
import Synchronization

// What `AssistantTurn` shares between thinking and speaking: which sentence is playing, and
// whether the turn was stopped.

/// Which sentence is playing, and which marks made it on screen.
final class Playing: Sendable {
    private struct State {
        var current = 0
        var ended = false
        var drawn: [Int: Int] = [:]
        var draws: [Task<Void, Never>] = []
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
    /// Sentence `index`, queued to play: its words, no marks.
    func said(_ index: Int, _ sentence: MarkedSentences.Sentence) {
        state.withLock { $0.sentences[index] = sentence.text }
    }
    /// What the user heard: the sentences that started playing, in order.
    var heard: String {
        state.withLock { state in
            state.started.sorted().compactMap { state.sentences[$0] }.filter { !$0.isEmpty }.joined(separator: " ")
        }
    }
    var allStarted: Bool { state.withLock { $0.started.count == $0.sentences.count } }
    func end() { state.withLock { $0.ended = true } }
    var isOver: Bool { state.withLock { $0.ended } }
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
