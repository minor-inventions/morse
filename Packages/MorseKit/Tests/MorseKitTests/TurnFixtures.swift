import Foundation
import Synchronization
import Testing

@testable import MorseCore
@testable import MorseModels
@testable import MorseVoice

/// A model that writes `pieces`, waiting `gap` before each, then fails with `error` if set.
struct Writer: Assistant {
    let name = "Fake"
    let pieces: [String]
    var gap: Duration = .zero
    var error: AssistantError?

    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                for piece in pieces {
                    if gap > .zero { try? await Task.sleep(for: gap) }  // timing-ok: paces the fake's output
                    if Task.isCancelled { return continuation.finish(throwing: CancellationError()) }
                    continuation.yield(piece)
                }
                continuation.finish(throwing: error)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// A voice that keeps what it was given, so we can check no markup got through.
final class Ears: TextToSpeech {
    let name: String
    init(name: String = "Fake") { self.name = name }
    let said = Mutex<[String]>([])
    func speak(_ sentence: String) async throws -> SpokenAudio {
        said.withLock { $0.append(sentence) }
        return SpokenAudio(samples: Array(repeating: 0.1, count: max(1, sentence.count)), sampleRate: 24_000)
    }
}

/// Starts each sentence immediately. A held answer waits for stop, even if stop comes first.
final class FakeOutput: AudioOutput {
    let played = Mutex<[Int]>([])
    let stops = Mutex(0)
    private let stopped = AsyncStream<Void>.makeStream()

    init(holds: Bool = false) {
        if !holds { stopped.continuation.finish() }
    }

    func play(_ audio: SpokenAudio) async throws { played.withLock { $0.append(audio.samples.count) } }
    func drain() async { for await _ in stopped.stream {} }
    func stop() async {
        stops.withLock { $0 += 1 }
        stopped.continuation.finish()
    }
}

/// Calls `started` for each sentence only when the one before it has "played": the test
/// plays them one by one.
final class Queue: AudioOutput {
    private struct State {
        var permits = 1  // The first sentence starts immediately. next() may arrive before play().
        var pending: [@Sendable () -> Void] = []
        var starting = 0
    }
    private let state = Mutex(State())
    private let stopped = AsyncStream<Void>.makeStream()
    let holds: Bool
    init(holds: Bool = false) { self.holds = holds }

    func play(_ audio: SpokenAudio) async throws {}
    func play(_ audio: SpokenAudio, started: @escaping @Sendable () -> Void) async throws {
        let ready = state.withLock { state in
            guard state.permits > 0 else {
                state.pending.append(started)
                return false
            }
            state.permits -= 1
            return true
        }
        if ready { started() }
    }

    func next() {
        let start = state.withLock { state -> (@Sendable () -> Void)? in
            guard !state.pending.isEmpty else { state.permits += 1; return nil }
            state.starting += 1
            return state.pending.removeFirst()
        }
        guard let start else { return }
        start()
        state.withLock { $0.starting -= 1 }
    }

    func drain() async {
        if holds {
            for await _ in stopped.stream {}
            return
        }
        // A dequeued callback can still be registering its drawing task.
        while !Task.isCancelled, state.withLock({ !$0.pending.isEmpty || $0.starting > 0 }) {
            do { try await Task.sleep(for: .milliseconds(5)) } catch { return }  // timing-ok: polls for a condition
        }
    }
    func stop() async { stopped.continuation.finish() }
}

@MainActor func waitForDrawing(
    waitMilliseconds: Int = 2500, at location: SourceLocation = #_sourceLocation, _ condition: @MainActor () -> Bool
) async throws {
    for _ in 0..<(waitMilliseconds / 5) {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(5))  // timing-ok: polls for a condition, capped
    }
    #expect(condition(), "Timed out waiting for the drawing", sourceLocation: location)
}
