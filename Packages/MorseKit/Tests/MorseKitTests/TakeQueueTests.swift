import MorseContext
import MorseCore
import MorseInsert
import MorsePipeline
import Testing

@Suite struct TakeQueueTests {
    @MainActor @Test("A password or either secure app stays private through a route change and release")
    func privacy() {
        let a = FrontApp(name: "First", bundleID: nil, pid: 41)
        let b = FrontApp(name: "Second", bundleID: nil, pid: 72)
        for holder: Int32? in [41, 72, nil] {
            let take = TakePrivacy(front: a)
            let released = take
            #expect(take.check(current: b, passwordField: holder == nil, secureInput: { $0?.pid == holder }))
            #expect(released.check(current: a, passwordField: false, secureInput: { _ in false }))
            #expect(take.front == a)
        }
        let next = TakePrivacy(front: b)
        #expect(!next.check(current: a, passwordField: false, secureInput: { $0?.pid == 99 }))
    }

    @Test("A short second recording waits for a delayed first result, with no third slot")
    func ordered() throws {
        var takes = TakeQueue<String>(overlap: true)
        let firstID = takes.begin(.dictationKey)
        let first = try #require(firstID)
        takes.release(first, as: .dictationKey)
        takes.supply("first", for: first)
        #expect(takes.next() == "first")
        let secondID = takes.begin(.dictationKey)
        let second = try #require(secondID)
        takes.release(second, as: .dictationKey)
        #expect(takes.begin(.dictationKey) == nil)
        takes.supply("second", for: second)
        #expect(takes.next() == nil)
        takes.remove(first)
        #expect(takes.next() == "second")
        takes.remove(second)
        #expect(takes.isEmpty)
    }

    @Test("Overlap is opt-in and only between dictations, including after a mid-take switch")
    func isolated() {
        var standard = TakeQueue<String>()
        _ = standard.begin(.dictationKey)
        standard.release(1, as: .dictationKey)
        standard.supply("first", for: 1)
        #expect(standard.next() == "first")
        #expect(standard.begin(.dictationKey) == nil)
        for start: Route.Start in [.assistantKey, .wake] {
            var takes = TakeQueue<String>(overlap: true)
            _ = takes.begin(.dictationKey)
            takes.release(1, as: .dictationKey)
            takes.supply("first", for: 1)
            #expect(takes.next() == "first")
            #expect(takes.begin(start) == nil)
            #expect(takes.begin(.dictationKey) == 2)
            #expect(!takes.canPrepareQuestion)
            takes.remove(1)
            #expect(takes.canPrepareQuestion)
            takes.release(2, as: start)
            takes.supply("switched", for: 2)
            #expect(takes.next() == "switched")
            #expect(takes.begin(.dictationKey) == nil)
        }
    }

    @Test(
        "A delayed fallback points to History only if the next take replaces the clipboard", arguments: [true, false])
    func delayedCopy(replace: Bool) {
        var takes = TakeQueue<String>(overlap: true)
        _ = takes.begin(.dictationKey)
        takes.release(1, as: .dictationKey)
        takes.supply("first", for: 1)
        let first = takes.next()
        #expect(takes.begin(.dictationKey) == 2)
        let a = PasteTarget(pid: 41, secureInput: false, passwordField: false)
        let b = PasteTarget(pid: 72, secureInput: false, passwordField: false)
        guard case .copy(let reason) = a.decision(frontPID: 72, allowed: true) else {
            Issue.record("Expected a fallback copy after switching apps")
            return
        }
        var clipboard = first
        #expect(takes.notice(problem: reason) == nil)
        takes.remove(1)
        if replace {
            takes.release(2, as: .dictationKey)
            takes.supply("second", for: 2)
            #expect(b.decision(frontPID: 72, allowed: true) == .paste(72, concealed: false))
            clipboard = takes.next()
            #expect(takes.notice(landed: true) == .earlierDictation)
            #expect(Problem.earlierDictation.message.contains("History"))
        } else {
            takes.remove(2)
            #expect(takes.notice() == .pasteAppChanged)
        }
        #expect(clipboard == (replace ? "second" : "first"))
        #expect(takes.notice() == nil)
    }

    @Test("Cancel one take, keep the other, and ignore late or repeated callbacks")
    func cancel() {
        var takes = TakeQueue<String>(overlap: true)
        #expect(takes.begin(.dictationKey) == 1)
        takes.release(1, as: .dictationKey)
        takes.supply("first", for: 1)
        takes.supply("duplicate", for: 1)
        #expect(takes.next() == "first")
        #expect(takes.begin(.dictationKey) == 2)
        takes.remove(2)
        takes.release(2, as: .dictationKey)
        takes.supply("cancelled", for: 2)
        #expect(takes.begin(.dictationKey) == 3)
        #expect(takes.next() == nil)
        takes.remove(1)
        #expect(takes.recording == 3)
        takes.release(3, as: .dictationKey)
        takes.remove(1)
        takes.supply("late", for: 1)
        takes.supply("third", for: 3)
        #expect(takes.next() == "third")
        takes.remove(3)
        #expect(takes.isEmpty)
    }

    @Test("Wait for the recorder tail before admitting the next take")
    func draining() {
        var takes = TakeQueue<String>(overlap: true)
        #expect(takes.begin(.dictationKey) == 1)
        takes.release(1, as: .dictationKey)
        #expect(takes.begin(.dictationKey) == nil)
        takes.supply("complete", for: 1)
        #expect(takes.next() == "complete")
        #expect(takes.begin(.dictationKey) == 2)
    }

    @Test("A queued interruption can't be followed by a paste over its only copy")
    func recovery() {
        var takes = TakeQueue<String>(overlap: true)
        #expect(takes.begin(.dictationKey) == 1)
        takes.release(1, as: .dictationKey)
        takes.supply("first", for: 1)
        #expect(takes.next() == "first")
        #expect(takes.begin(.dictationKey) == 2)
        takes.release(2, as: .dictationKey)
        takes.supply("partial", for: 2, interrupted: true)
        takes.remove(1)
        #expect(takes.next() == "partial")
        #expect(takes.begin(.dictationKey) == nil)
        takes.remove(2)
        #expect(takes.begin(.dictationKey) == 3)
    }
}
