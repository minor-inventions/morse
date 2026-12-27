import Foundation
import MorseAgentWaiting
import Testing

@Suite("The waiting list")
struct WaitingTests {
    let start = Date(timeIntervalSince1970: 1_000_000)

    func signal(_ tool: String, _ session: String?, _ state: AgentSignal.State, folder: String = "/p") -> AgentSignal {
        AgentSignal(tool: tool, session: session, state: state, destination: .init(folder: folder))!
    }

    @Test("Newest needs-you first, then newest done")
    func order() {
        var list = Waiting()
        list.receive(signal("claude", "a", .done), at: start)
        list.receive(signal("claude", "b", .needsYou), at: start + 1)
        list.receive(signal("codex", "c", .done), at: start + 2)
        list.receive(signal("codex", "d", .needsYou), at: start + 3)
        #expect(list.items.map(\.key.session) == ["id:d", "id:b", "id:c", "id:a"])
        #expect(list.top?.key.session == "id:d")
        #expect(list.needsYouCount == 2 && list.summary == "4 waiting, 2 need you")
    }

    @Test("A repeat within the debounce is one event; a change of state or a later repeat is new")
    func debounce() {
        var list = Waiting()
        let r1 = list.receive(signal("codex", "a", .done), at: start)
        #expect(r1)
        let r2 = list.takeArrival()
        #expect(r2 != nil)
        let r3 = list.receive(signal("codex", "a", .done), at: start + 4)
        #expect(!r3)
        let r4 = list.takeArrival()
        #expect(r4 == nil)
        #expect(list.items.first?.since == start)
        let r5 = list.receive(signal("codex", "a", .needsYou), at: start + 5)
        #expect(r5)
        let r6 = list.takeArrival()
        #expect(r6?.item.state == .needsYou)
        let r7 = list.receive(signal("codex", "a", .needsYou), at: start + 5 + Waiting.debounce)
        #expect(r7)
        let r8 = list.takeArrival()
        #expect(r8 != nil)
        #expect(list.items.count == 1)
    }

    @Test("The same session working again clears it; so does going to it")
    func clearing() {
        var list = Waiting()
        list.receive(signal("claude", "a", .needsYou), at: start)
        list.receive(signal("claude", "b", .done), at: start)
        let r9 = list.receive(signal("claude", "a", .clear), at: start + 1)
        #expect(r9)
        #expect(list.items.map(\.key.session) == ["id:b"])
        let r10 = list.receive(signal("claude", "zz", .clear), at: start + 1)
        #expect(!r10)
        // Another tool's session with the same id is someone else.
        let r11 = list.receive(signal("codex", "b", .clear), at: start + 1)
        #expect(!r11)
        let r12 = list.clear(list.top!.key)
        #expect(r12)
        #expect(list.isEmpty && list.top == nil)
    }

    @Test("A session ending takes away its prompt but keeps its done: `claude -p` ends right after stopping")
    func ending() {
        var list = Waiting()
        list.receive(signal("claude", "a", .done), at: start)
        list.receive(signal("claude", "b", .needsYou), at: start)
        let r1 = list.receive(signal("claude", "a", .ended), at: start + 0.015)
        #expect(!r1)
        let r2 = list.receive(signal("claude", "b", .ended), at: start + 1)
        #expect(r2)
        #expect(list.items.map(\.key.session) == ["id:a"])
    }

    @Test("One glance per arrival, for the newest, and none for a session already cleared")
    func arrivals() {
        var list = Waiting()
        list.receive(signal("claude", "a", .done), at: start)
        list.receive(signal("claude", "b", .done), at: start + 1)
        let r13 = list.takeArrival()
        #expect(r13?.item.key.session == "id:b")
        let r14 = list.takeArrival()
        #expect(r14 == nil)
        list.receive(signal("claude", "c", .needsYou), at: start + 2)
        list.receive(signal("claude", "c", .clear), at: start + 3)
        let r15 = list.takeArrival()
        #expect(r15 == nil)
    }

    @Test("Done lasts 30 minutes and needs-you 4 hours; one timer covers the next")
    func expiry() {
        var list = Waiting()
        list.receive(signal("claude", "a", .done), at: start)
        list.receive(signal("claude", "b", .needsYou), at: start)
        #expect(list.nextExpiry == start + Waiting.doneLifetime)
        let r16 = list.expire(at: start + Waiting.doneLifetime - 1)
        #expect(!r16)
        let r17 = list.expire(at: start + Waiting.doneLifetime)
        #expect(r17)
        #expect(list.items.map(\.state) == [.needsYou])
        #expect(list.nextExpiry == start + Waiting.needsYouLifetime)
        let r18 = list.expire(at: start + Waiting.needsYouLifetime)
        #expect(r18)
        #expect(list.isEmpty && list.nextExpiry == nil)
    }

    @Test("Sessions without an id are told apart by folder; the list stays small under a flood")
    func keysAndCapacity() {
        var list = Waiting()
        list.receive(signal("cursor", nil, .done, folder: "/a"), at: start)
        list.receive(signal("cursor", nil, .done, folder: "/b"), at: start)
        #expect(list.items.count == 2)
        list.receive(signal("claude", "keep", .needsYou), at: start)
        for i in 0..<100 { list.receive(signal("spam", "\(i)", .done), at: start + Double(i)) }
        #expect(list.items.count == Waiting.capacity)
        #expect(list.top?.key.session == "id:keep")
        #expect(list.items.last?.key.session == "id:85")
    }
}
