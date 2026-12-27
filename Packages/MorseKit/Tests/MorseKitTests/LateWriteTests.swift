import MorseShell
import Testing

@MainActor
@Suite struct LateWriteTests {
    @Test("Dictation over a task starts the mic first, then writes history once, as it is by then")
    func afterTheEvent() async {
        let late = LateWrite()
        let desk = RequestDesk()
        desk.history.add("Reply to Ana", app: "Mail", answer: "Stopped", steps: [])
        var log: [String] = []
        late.schedule { log.append("write \(desk.history.entries.count)") }
        late.schedule { log.append("write \(desk.history.entries.count)") }
        log.append("mic")
        desk.history.removeAll()
        for _ in 0..<500 where log.count < 2 { await Task.yield() }
        for _ in 0..<10 { await Task.yield() }
        #expect(log == ["mic", "write 0"])
    }

    @Test("Quitting writes at once, and not again")
    func quitting() async {
        let late = LateWrite()
        var writes = 0
        late.schedule { writes += 1 }
        late.flush()
        #expect(writes == 1)
        late.flush()
        for _ in 0..<10 { await Task.yield() }
        #expect(writes == 1)
        late.schedule { writes += 1 }
        for _ in 0..<500 where writes < 2 { await Task.yield() }
        #expect(writes == 2)
    }
}
