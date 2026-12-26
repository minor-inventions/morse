import Foundation
import MorseCore
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

/// Signs read in order, the last one again once they run out; counts the reads.
private final class Reads: Sendable {
    let queue: Mutex<[PageLoad.Signs?]>
    let taken = Mutex(0)
    init(_ list: [PageLoad.Signs?]) { queue = Mutex(list) }
    func next() -> PageLoad.Signs? {
        taken.withLock { $0 += 1 }
        return queue.withLock { $0.count > 1 ? $0.removeFirst() : $0.first ?? nil }
    }
}

@Suite struct PageLoadTests {
    let loading = PageLoad.Signs(stop: true)
    let idle = PageLoad.Signs()

    @Test("A title says loading only when it starts with the word or trails off")
    func titles() {
        for title in ["Loading — Test Forms", "loading", "Loading...", "Inbox (loading…)", "Please wait"] {
            #expect(PageLoad.titleLoads(title), "\(title)")
        }
        for title in ["Loading dock supplies", "Loadings", "New contact — Test Forms", "", nil] as [String?] {
            #expect(!PageLoad.titleLoads(title), "\(title ?? "nil")")
        }
    }

    @Test("The Reload button turned Stop, as Chrome and Safari name it")
    func stopButton() {
        #expect(PageLoad.isStop("Stop"))
        #expect(PageLoad.isStop("Stop loading this page"))
        #expect(PageLoad.isStop("Stop — Stop loading this page"))
        #expect(!PageLoad.isStop("Reload"))
        #expect(!PageLoad.isStop("Stop sharing"))
        #expect(!PageLoad.isStop(nil))
    }

    @Test("Only a sign that is new since the look counts")
    func newSigns() {
        #expect(loading.loading(since: idle))
        #expect(loading.loading(since: nil))
        #expect(!loading.loading(since: loading))
        // A page that is always busy doesn't hold up a turn; a load it starts still does.
        let busy = PageLoad.Signs(busy: true)
        #expect(!busy.loading(since: busy))
        #expect(PageLoad.Signs(stop: true, busy: true).loading(since: busy))
        #expect(!idle.loading(since: nil))
    }

    @Test("A window that lost its page counts only when the look had one in that app")
    func blankWindow() {
        let blank = PageLoad.Signs(blank: true)
        #expect(blank.loading(since: idle))
        // An app with no web page at all, or a look in another app, or a look that couldn't tell.
        #expect(!blank.loading(since: blank))
        #expect(!blank.loading(since: nil))
        #expect(!blank.loading(since: PageLoad.Signs(window: "Shop", controls: [])))
    }

    @Test("A look's own window title and controls give its signs")
    func signsFromALook() {
        let stop = AppControl(number: 1, role: "button", label: "Stop", value: nil, frame: .zero)
        #expect(PageLoad.Signs(window: "Loading — Shop", controls: []) == PageLoad.Signs(title: true, blank: true))
        #expect(PageLoad.Signs(window: "Shop", controls: [stop]) == PageLoad.Signs(stop: true, blank: true))
    }

    @Test("A load is waited for until its signs go, read every 100 ms")
    func waitsForTheLoad() async {
        let clock = SkippingClock()
        let reads = Reads([loading, loading, loading, idle])
        let waited = await PageLoad.wait(since: idle, clock: clock) { reads.next() }
        #expect(waited == PageLoad.Waited(took: .milliseconds(300), loaded: true))
        #expect(reads.taken.withLock { $0 } == 4)
    }

    @Test("Nothing loading after the steps: no wait at all")
    func nothingLoading() async {
        let clock = SkippingClock()
        #expect(await PageLoad.wait(since: idle, clock: clock) { idle } == nil)
        // Already loading at the look: not Morse's load to wait for.
        #expect(await PageLoad.wait(since: loading, clock: clock) { loading } == nil)
        #expect(await PageLoad.wait(since: idle, clock: clock) { nil } == nil)
        #expect(clock.elapsed.withLock { $0 } == .zero)
    }

    @Test("A page that never finishes is looked at after 10 s, and said to be loading")
    func neverFinishes() async {
        let clock = SkippingClock()
        let waited = await PageLoad.wait(since: idle, clock: clock) { loading }
        #expect(waited == PageLoad.Waited(took: PageLoad.longest, loaded: false))
    }

    @Test("A read that fails mid-wait (a password came up) ends the wait")
    func readFails() async {
        let clock = SkippingClock()
        let reads = Reads([loading, nil])
        let waited = await PageLoad.wait(since: idle, clock: clock) { reads.next() }
        #expect(waited == PageLoad.Waited(took: .milliseconds(100), loaded: true))
    }

    @Test("After steps, the run waits for the page, logs the wait, and the next look needs no planner wait")
    func runWaitsForThePage() async throws {
        final class Loading: Observer {
            let waits = Mutex(0)
            let answer: PageLoad.Waited
            init(_ answer: PageLoad.Waited) { self.answer = answer }
            func observe() async throws -> Sight { AgentFixtures.observation }
            func waitForPage(after seen: Sight) async -> PageLoad.Waited? {
                waits.withLock { $0 += 1 }
                return answer
            }
        }
        struct Live: CommandExecutor {
            var isLive: Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String { "ran" }
        }
        for loaded in [true, false] {
            let observer = Loading(PageLoad.Waited(took: .milliseconds(1500), loaded: loaded))
            let replies = Mutex(["press return\n", "done\n"])
            let planner = ScriptedPlanner { _ in
                AsyncThrowingStream { output in
                    output.yield(replies.withLock { $0.removeFirst() })
                    output.finish()
                }
            }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let log = StepLog(url: folder.appendingPathComponent("steps.jsonl"))
            defer { try? FileManager.default.removeItem(at: folder) }
            let run = AgentRun(task: "go", planner: planner, observer: observer, executor: Live(), turns: 2, log: log)
            #expect(try await run.run { _ in } == .done(nil))
            // Only after Morse's own steps: never before the first look.
            #expect(observer.waits.withLock { $0 } == 1)
            let texts = planner.asked.withLock { $0.map(\.text) }
            #expect(texts.count == 2)
            #expect(texts[1].contains("still loading after 10 s") == !loaded)
            #expect(!texts[0].contains("still loading"))
            let lines = (try? String(contentsOf: log.url, encoding: .utf8)) ?? ""
            #expect(lines.contains("\"step\":\"load\""))
        }
    }
}
