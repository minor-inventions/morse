import ApplicationServices
import Foundation
import MorseContext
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
    @Test("An unverified early look is replaced once and later looks are fresh", .timeLimit(.minutes(1)))
    func unverifiedThenNew() async throws {
        let observer = Looks()
        let reports = Mutex<[LookAhead.Outcome]>([])
        let start = ContinuousClock.now
        let early = LookAhead(observer, started: start, now: { start }) { outcome in
            reports.withLock { $0.append(outcome) }
        }
        // The look started before anyone asked for it.
        while observer.count.withLock({ $0 }) == 0 { await Task.yield() }
        #expect(try await early.observe().window == "look 2")
        #expect(try await early.observe().window == "look 3")
        #expect(reports.withLock { $0 } == [.unverified])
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

    @Test("Only a complete matching picture is reusable, never stale handles")
    func verifiedPicture() async throws {
        var sight = AgentFixtures.observation
        sight.pid = 1_000_042
        sight.windowFrame = AgentFixtures.geometry.display
        sight.lookFocus = .init(AXUIElementCreateApplication(1_000_042), secure: false, window: sight.windowFrame)
        struct Stable: Observer {
            let sight: Sight
            func observe() async throws -> Sight { sight }
        }
        let reports = Mutex<[LookAhead.Outcome]>([])
        let start = ContinuousClock.now
        let early = LookAhead(Stable(sight: sight), started: start, now: { start }) { outcome in
            reports.withLock { $0.append(outcome) }
        }
        #expect(try await early.observe().picture == sight.picture)
        early.cancel()
        #expect(reports.withLock { $0 } == [.reused])
        let changes: [(inout Sight) -> Void] = [
            { $0.front = "Other" }, { $0.pid = 42 }, { $0.windowFrame?.origin.x += 1 },
            { $0.lookFocus = nil },
            { $0.lookFocus = .init(AXUIElementCreateApplication(1_000_043), secure: false, window: $0.windowFrame) },
            { $0.picture?.jpeg.append(4) }, { $0.picture = nil }, { $0.controls.removeLast() },
            { $0.partial = true }, { $0.gaps = ["no Accessibility"] },
        ]
        for change in changes {
            var changed = sight
            change(&changed)
            #expect(!LookAhead.matches(sight, changed))
        }
    }

    @Test("A look at the age limit is discarded even if the screen might match")
    func expired() async throws {
        let reports = Mutex<[LookAhead.Outcome]>([])
        let early = LookAhead(Looks(), started: .now - LookAhead.freshest) { outcome in
            reports.withLock { $0.append(outcome) }
        }
        #expect(try await early.observe().window == "look 2")
        #expect(reports.withLock { $0 } == [.expired])
    }

    @Test("Cancelling a claimed read does not start a replacement", .timeLimit(.minutes(1)))
    func cancelDuringRead() async throws {
        let observer = Looks(holdFirst: true)
        let early = LookAhead(observer)
        while observer.count.withLock({ $0 }) == 0 { await Task.yield() }
        let read = Task { try await early.observe() }
        read.cancel()
        await #expect(throws: CancellationError.self) { _ = try await read.value }
        early.cancel()
        #expect(observer.count.withLock { $0 } == 1)
    }

    @Test("A local request discards speculation and forwards only the requested read")
    func scopedReads() async throws {
        struct Scoped: Observer {
            func observe() async throws -> Sight { Sight(app: "full") }
            func observeBrowser() async throws -> Sight { Sight(app: "browser") }
            func observeControls() async throws -> Sight { Sight(app: "controls") }
        }
        let reports = Mutex<[LookAhead.Outcome]>([])
        let early = LookAhead(Scoped()) { outcome in reports.withLock { $0.append(outcome) } }
        #expect(try await early.observeBrowser().app == "browser")
        #expect(try await early.observeControls().app == "controls")
        #expect(reports.withLock { $0 } == [.unused])
    }
}
