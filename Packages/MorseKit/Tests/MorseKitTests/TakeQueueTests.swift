import MorsePipeline
import Testing

@Suite struct TakeQueueTests {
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
            takes.remove(1)
            _ = takes.begin(.dictationKey)
            takes.release(2, as: start)
            takes.supply("switched", for: 2)
            #expect(takes.next() == "switched")
            #expect(takes.begin(.dictationKey) == nil)
        }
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
