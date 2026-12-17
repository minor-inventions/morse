import Foundation
import Synchronization
import Testing

@testable import MorseDo

/// Each look is a new one, numbered in its window title. The first can be held until it's
/// cancelled, and a password can be made to show.
private final class Looks: Observer {
    let count = Mutex(0)
    let password = Mutex(false)
    let holdFirst: Bool

    init(holdFirst: Bool = false) { self.holdFirst = holdFirst }

    func observe() async throws -> Sight {
        let number = count.withLock {
            $0 += 1
            return $0
        }
        // timing-ok: never waited out; only cancelling the look ends it.
        if holdFirst, number == 1 { try await Task.sleep(for: .seconds(3600)) }
        var sight = AgentFixtures.observation
        sight.window = "look \(number)"
        return sight
    }

    func check() async throws {
        if password.withLock({ $0 }) { throw AgentError.privateScreen }
    }
}

@Suite struct LookAheadTests {
    @Test("The first look starts at once and is the run's first; later looks are new ones", .timeLimit(.minutes(1)))
    func firstThenNew() async throws {
        let observer = Looks()
        let early = LookAhead(observer)
        // The look started before anyone asked for it.
        while observer.count.withLock({ $0 }) == 0 { await Task.yield() }
        #expect(try await early.observe().window == "look 1")
        #expect(try await early.observe().window == "look 2")
    }

    @Test("A dropped look is cancelled, never handed to a run: the next look is fresh", .timeLimit(.minutes(1)))
    func dropped() async throws {
        let observer = Looks(holdFirst: true)
        let early = LookAhead(observer)
        while observer.count.withLock({ $0 }) == 0 { await Task.yield() }
        early.cancel()
        // The held look would never end had it not been cancelled.
        #expect(try await early.observe().window == "look 2")
    }

    @Test("A correction after a quick open discards the pre-open frame", .timeLimit(.minutes(1)))
    func followed() async throws {
        let observer = Looks()
        let early = LookAhead(observer)
        while observer.count.withLock({ $0 }) == 0 { await Task.yield() }
        let target = try #require(QuickCommand.target("open gmail"))
        await early.follow(target)
        #expect(try await early.observe().window == "look 2")
    }

    @Test("A password in front when the early look ran fails the run's first look, as it would have")
    func privateScreen() async {
        let early = LookAhead(FixedObserver(refuse: true))
        await #expect(throws: AgentError.privateScreen) { _ = try await early.observe() }
    }

    @Test("A password that shows after the early look, before the key goes up, fails the run's first look too")
    func privateLater() async throws {
        let observer = Looks()
        let early = LookAhead(observer)
        while observer.count.withLock({ $0 }) == 0 { await Task.yield() }
        observer.password.withLock { $0 = true }
        await #expect(throws: AgentError.privateScreen) { _ = try await early.observe() }
    }

    @Test("An early look that failed on a password the user then closed is taken again at key up")
    func clearedSince() async throws {
        final class ClosedSince: Observer {
            let looks = Mutex(0)
            func observe() async throws -> Sight {
                let first = looks.withLock {
                    $0 += 1
                    return $0 == 1
                }
                if first { throw AgentError.privateScreen }
                return AgentFixtures.observation
            }
        }
        let observer = ClosedSince()
        let early = LookAhead(observer)
        _ = try await early.observe()
        #expect(observer.looks.withLock { $0 } == 2)
    }
}
