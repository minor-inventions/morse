import Foundation
import Synchronization
import Testing

@testable import MorseDo

/// An observer that counts its looks.
private final class CountingObserver: Observer {
    let looks = Mutex(0)

    func observe() async throws -> Sight {
        looks.withLock { $0 += 1 }
        return AgentFixtures.observation
    }
}

@Suite struct LookAheadTests {
    @Test("The first look starts at once and is the run's first; later looks are new ones", .timeLimit(.minutes(1)))
    func firstThenNew() async throws {
        let observer = CountingObserver()
        let early = LookAhead(observer)
        // The look started before anyone asked for it.
        while observer.looks.withLock({ $0 }) == 0 { await Task.yield() }
        _ = try await early.observe()
        #expect(observer.looks.withLock { $0 } == 1)
        _ = try await early.observe()
        #expect(observer.looks.withLock { $0 } == 2)
    }

    @Test("A dropped look is never handed to a run: the next look is taken fresh")
    func dropped() async throws {
        let observer = CountingObserver()
        let early = LookAhead(observer)
        early.cancel()
        _ = try await early.observe()
        // At most the dropped look (if it had started) and the fresh one.
        #expect((1...2).contains(observer.looks.withLock { $0 }))
    }

    @Test("A password in front when the early look ran fails the run's first look, as it would have")
    func privateScreen() async {
        let early = LookAhead(FixedObserver(refuse: true))
        await #expect(throws: AgentError.privateScreen) { _ = try await early.observe() }
    }
}
