import Foundation
import MorseDo
import MorseModels
import Synchronization
import Testing

@testable import MorseShell

/// A text reply may be asked for while the slow on-device check still runs.
@Suite(.timeLimit(.minutes(1))) struct EarlyReplyTests {
    /// Every label the check could answer with, nonsense, and a failure.
    private static let answers = TaskIntent.allCases.map(\.rawValue) + ["nonsense", ""]
    private static let plain = [
        "hmm so what about the second one", "Why is that better", "okay and the reason for it",
    ]
    /// One answer of the check would act, look, draw or let Morse ask by itself.
    private static let others = [
        "Close the current spreadsheet", "Any accessibility issues on my computer screen?",
        "I'd love a sketch of a treehouse", "Draw a tree in Keynote", "In Atlas, select the first row",
    ]
    /// Morse does these on the Mac, without any model.
    private static let onMac = ["Open Calculator", "Find files about taxes", "Press the Reply button"]

    private struct Checker: LocalTextEngine {
        let label: String
        /// Never answers: only cancelling ends it.
        var stalls = false
        var isInstalled: Bool { true }
        func prewarm() async {}
        func generate(
            instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) throws -> Void
        )
            async throws
        {
            if stalls {
                let (never, open) = AsyncStream<Void>.makeStream()
                for await _ in never {}
                open.finish()
                try Task.checkCancellation()
            }
            if label.isEmpty { throw URLError(.timedOut) }
            try receive(label)
        }
    }

    /// As Claude Code: a session, and no earlier chat.
    private struct Session: SessionPlanner {
        var provider: String { "Session" }
        var model: String { "session" }
        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> { .init { $0.finish() } }
        func openSession() -> any PlannerSession { fatalError("Never opened to route a request") }
    }

    private func request(_ text: String, planner: any Planner, talked: Bool) -> AssistantRequest {
        var history = RecentDictations()
        if talked { history.add("Name two fruits", app: "", answer: "Apple and pear.", steps: []) }
        return AssistantRequest(text, entry: .chat, history: history.entries, planner: planner)
    }

    // Off the main actor, which the whole test run shares: waiting for it at every step made this slow.
    private func route(
        _ text: String, label: String, stalls: Bool = false, planner: any Planner = ScriptedPlanner(pieces: []),
        talked: Bool = false, replies: @escaping @Sendable () -> Void
    ) async -> AssistantRequest.Destination {
        await request(text, planner: planner, talked: talked).resolve(
            planner: planner, specialist: nil, engine: Checker(label: label, stalls: stalls),
            applicationExists: { _ in true }, replies: replies)
    }

    /// What the check answers can't change what it may answer, so each label needs one full route here;
    /// the table below holds every label against every request.
    @Test func sentOnceWhateverTheCheckAnswers() async {
        for (index, label) in Self.answers.enumerated() {
            let text = Self.plain[index % 3]
            let calls = Mutex(0)
            let result = await route(text, label: label, talked: index / 3 % 2 == 1) { calls.withLock { $0 += 1 } }
            #expect(calls.withLock { $0 } == 1, "\(text), \(label)")
            guard case .text = result else { Issue.record("\(text), \(label) → \(result)"); continue }
        }
    }

    @Test func everyAnswerIsATextReplyOrNothingGoesEarly() async {
        let planner = ScriptedPlanner(pieces: [])
        for talked in [false, true] {
            for (texts, onlyText) in [(Self.plain, true), (Self.others, false)] {
                for text in texts {
                    let request = request(text, planner: planner, talked: talked)
                    #expect(request.destination == .classify, "\(text)")
                    let context = request.context
                    let prior = IntentPrior.choose(text, context: context.visual, entry: .chat)
                    // `nil` is a check that failed or ran out of time.
                    let labels: [TaskIntent?] = TaskIntent.allCases + [nil]
                    if onlyText {
                        for label in labels {
                            let route = AssistantIntent.resolve(label, text: text, context: context, prior: prior)
                            let end = request.resolved(route.leavingDrawingToModel(text, planner: planner))
                            guard case .text = end else { Issue.record("\(text) → \(end)"); continue }
                        }
                        let late = AssistantIntent.fallback(text, context: context, prior: prior, verifying: false)
                        guard case .text = request.resolved(late) else { Issue.record("\(text) → \(late)"); continue }
                    } else {
                        _ = await route(text, label: "answer", talked: talked) { Issue.record("Sent early: \(text)") }
                    }
                }
            }
        }
        for text in Self.onMac {
            let request = request(text, planner: planner, talked: false)
            #expect(request.macCommand != nil && !request.needsPlanner, "\(text) → \(request.destination)")
            for label in ["answer", "act", ""] {
                _ = await route(text, label: label, talked: false) { Issue.record("Sent early: \(text)") }
            }
        }
    }

    @Test func neverForAConnectionWithASession() async {
        for text in Self.plain {
            _ = await route(text, label: "answer", planner: Session()) { Issue.record("Started a session early") }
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
                reply.start()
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
        // Not early, early and still running, early and already answered.
        for (early, answered) in [(false, false), (true, false), (true, true)] {
            let asked = Mutex(0)
            let (ran, running) = AsyncStream<Void>.makeStream()
            let reply = EarlyReply {
                defer { running.yield() }
                return asked.withLock { count in
                    count += 1
                    return count
                }
            }
            if early { reply.start() }
            if answered { for await _ in ran { break } }
            reply.start()
            #expect(try await reply.value() == 1)
            reply.start()
            #expect(asked.withLock { $0 } == 1)
        }
    }

    @Test func aFailureWaitsForTheRoute() async {
        let (ran, running) = AsyncStream<Void>.makeStream()
        let reply = EarlyReply<String> {
            running.yield()
            throw URLError(.networkConnectionLost)
        }
        reply.start()
        for await _ in ran { break }
        await #expect(throws: URLError.self) { try await reply.value() }
    }

    @Test func nothingIsAskedForAfterCancel() async {
        let asked = Mutex(0)
        let reply = EarlyReply { asked.withLock { $0 += 1 } }
        reply.cancel()
        reply.start()
        await #expect(throws: CancellationError.self) { try await reply.value() }
        #expect(asked.withLock { $0 } == 0)
    }

    /// Stop, or a second request, reaches a reply already on its way.
    @Test func cancellingStopsTheCallUnderWay() async {
        for waits in [false, true] {
            let (stopped, stop) = AsyncStream<Void>.makeStream()
            let (asked, asking) = AsyncStream<Void>.makeStream()
            let planner = ScriptedPlanner { _ in
                AsyncThrowingStream { output in
                    output.onTermination = { _ in stop.yield() }
                    asking.yield()
                }
            }
            let reply = EarlyReply {
                try await AssistantReply.converse("Hello", planner: planner, history: [], memory: .init(.on))
            }
            reply.start()
            for await _ in asked { break }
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
