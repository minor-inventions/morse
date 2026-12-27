import Foundation
import MorseDo
import MorseModels
import Synchronization
import Testing

@testable import MorseShell

/// A text reply may be asked for while the slow on-device check still runs.
@MainActor @Suite(.timeLimit(.minutes(1))) struct EarlyReplyTests {
    /// Every label the check could answer with, nonsense, and a failure.
    static let answers = TaskIntent.allCases.map(\.rawValue) + ["nonsense", ""]

    private struct Checker: LocalTextEngine {
        let label: String
        /// Never answers: only cancelling ends it.
        var stalls = false
        var isInstalled: Bool { true }
        func prewarm() async {}
        func generate(instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) -> Void)
            async throws
        {
            if stalls {
                let (never, open) = AsyncStream<Void>.makeStream()
                for await _ in never {}
                open.finish()
                try Task.checkCancellation()
            }
            if label.isEmpty { throw URLError(.timedOut) }
            receive(label)
        }
    }

    /// As Claude Code: a session, and no earlier chat.
    private struct Session: SessionPlanner {
        var provider: String { "Session" }
        var model: String { "session" }
        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> { .init { $0.finish() } }
        func openSession() -> any PlannerSession { fatalError("Never opened to route a request") }
    }

    private func route(
        _ text: String, label: String, stalls: Bool = false, planner: any Planner = ScriptedPlanner(pieces: []),
        talked: Bool = false, replies: @escaping @Sendable () -> Void
    ) async -> AssistantRequest.Destination {
        var history = RecentDictations()
        if talked { history.add("Name two fruits", app: "", answer: "Apple and pear.", steps: []) }
        return await AssistantRequest(text, entry: .chat, history: history.entries, planner: planner).resolve(
            planner: planner, specialist: nil, engine: Checker(label: label, stalls: stalls),
            applicationExists: { _ in true }, replies: replies)
    }

    @Test func onlyWhenEveryAnswerIsATextReply() async {
        let plain = ["hmm so what about the second one", "Why is that better", "okay and the reason for it"]
        // One answer of the check would act, look, draw or let Morse ask by itself.
        let others = [
            "Close the current spreadsheet", "Any accessibility issues on my computer screen?",
            "I'd love a sketch of a treehouse", "Draw a tree in Keynote", "In Atlas, select the first row",
        ]
        for label in Self.answers {
            for talked in [false, true] {
                for text in plain {
                    let calls = Mutex(0)
                    let result = await route(text, label: label, talked: talked) { calls.withLock { $0 += 1 } }
                    #expect(calls.withLock { $0 } == 1, "\(text), \(label)")
                    guard case .text = result else { Issue.record("\(text), \(label) → \(result)"); continue }
                }
                for text in others where ["answer", "act", ""].contains(label) {
                    let request = AssistantRequest(
                        text, entry: .chat, history: [], planner: ScriptedPlanner(pieces: []))
                    #expect(request.destination == .classify, "\(text)")
                    _ = await route(text, label: label, talked: talked) { Issue.record("Sent early: \(text)") }
                }
            }
        }
    }

    @Test func neverForAConnectionWithASession() async {
        for label in Self.answers {
            _ = await route("hmm so what about the second one", label: label, planner: Session()) {
                Issue.record("Started a session early")
            }
        }
    }

    @Test func theReplyIsAskedForDuringTheCheck() async throws {
        let asked = Mutex(0)
        let (sent, sending) = AsyncStream<Void>.makeStream()
        let reply = EarlyReply {
            asked.withLock { $0 += 1 }
            sending.yield()
            return "Hello"
        }
        let routing = Task {
            await route("hmm so what about the second one", label: "answer", stalls: true) {
                Task { @MainActor in reply.start() }
            }
        }
        // The check is still stalled: only a reply asked for alongside it gets here.
        for await _ in sent { break }
        routing.cancel()
        _ = await routing.value
        #expect(try await reply.value() == "Hello")
        #expect(asked.withLock { $0 } == 1)
    }

    @Test func asksOnceHoweverTheRaceLands() async throws {
        for early in [false, true] {
            for settle in [false, true] {
                var asked = 0
                let reply = EarlyReply {
                    asked += 1; return asked
                }
                if early { reply.start() }
                if settle { for _ in 0..<20 { await Task.yield() } }
                reply.start()
                #expect(try await reply.value() == 1)
                reply.start()
                #expect(asked == 1)
            }
        }
    }

    @Test func aFailureWaitsForTheRoute() async {
        let reply = EarlyReply<String> { throw URLError(.networkConnectionLost) }
        reply.start()
        for _ in 0..<20 { await Task.yield() }
        await #expect(throws: URLError.self) { try await reply.value() }
    }

    @Test func nothingIsAskedForAfterCancel() async {
        var asked = 0
        let waiting = EarlyReply { asked += 1 }
        waiting.start()
        waiting.cancel()
        let unstarted = EarlyReply { asked += 1 }
        unstarted.cancel()
        unstarted.start()
        for reply in [waiting, unstarted] {
            await #expect(throws: CancellationError.self) { try await reply.value() }
        }
        #expect(asked == 0)
    }

    /// Stop, or a second request, reaches a reply already on its way.
    @Test func cancellingStopsTheCallUnderWay() async {
        for waits in [false, true] {
            let (stopped, stop) = AsyncStream<Void>.makeStream()
            let planner = ScriptedPlanner { _ in
                AsyncThrowingStream { output in output.onTermination = { _ in stop.yield() } }
            }
            let reply = EarlyReply {
                try await AssistantReply.converse("Hello", planner: planner, history: [], memory: .init(.on))
            }
            reply.start()
            while planner.asked.withLock({ $0.isEmpty }) { await Task.yield() }
            if waits {
                let waiter = Task { try await reply.value() }
                await Task.yield()
                waiter.cancel()
                await #expect(throws: (any Error).self) { try await waiter.value }
            } else {
                reply.cancel()
            }
            for await _ in stopped { break }
            #expect(planner.asked.withLock { $0.count } == 1)
        }
    }
}
