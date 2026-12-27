import Foundation
import MorseModels
import Synchronization
import Testing

@testable import MorseShell

@Suite("What an answer remembers and looks up")
struct AssistantMemoryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func about(_ facts: String...) -> AboutYou {
        var about = AboutYou()
        _ = about.apply(.init(added: facts.map { .init(text: $0) }))
        return about
    }

    private var history: [RecentDictations.Entry] {
        var recent = RecentDictations()
        recent.add("Plan a trip to Lisbon", app: "", at: now - 9 * 86400, answer: "Three days in Alfama.")
        recent.add("How do I boil an egg?", app: "", at: now - 5 * 86400, answer: "Seven minutes.")
        recent.add("Hello", app: "", at: now - 60, answer: "Hi.")
        return recent.entries
    }

    @Test("The model's lines come off the reply, in any order")
    func split() {
        let memory = AssistantMemory(.on, about: about("Lives in Porto"))
        let (reply, change) = memory.split(
            "Welcome to Lisbon!\n\n<forget>1</forget>\n<remember>Lives in Lisbon</remember>\n",
            request: "I moved to Lisbon")
        #expect(reply == "Welcome to Lisbon!")
        #expect(change.added.map(\.text) == ["Lives in Lisbon"])
        #expect(change.removed.map(\.text) == ["Lives in Porto"])
    }

    @Test("Lines that break a rule are dropped and never shown")
    func refused() {
        let on = AssistantMemory(.on)
        for line in [
            "<remember>Works at Acme</remember>", "<remember>Password is hunter2</remember>", "<forget>4</forget>",
            "<remember>cut sho",
        ] {
            let (reply, change) = on.split("Done.\n" + line, request: "Summarize this")
            #expect(reply == "Done.")
            #expect(change.isEmpty)
        }
        for mode in [AssistantMemory.Mode.off, .privateChat] {
            let (reply, change) = AssistantMemory(mode, about: about("Lives in Porto")).split(
                "Done.\n<remember>Is called Ana</remember>\n<forget>1</forget>", request: "Remember I'm called Ana")
            #expect(reply == "Done.")
            #expect(change.isEmpty)
        }
    }

    @Test(arguments: [true, false])
    func refusedMemory(spoken: Bool) {
        let memory = AssistantMemory(.on, about: about("Lives in Porto"), spoken: spoken)
        for request in [
            "Don't remember that I have diabetes.", "I don’t remember having diabetes.",
            "Do you remember my diabetes?", "I remember having diabetes.", "Please never save my diabetes.",
            "Don't remember I live in Porto.", "Do not keep Porto in memory.", "Never memorize Porto.",
            "I live in Porto don’t save this.", "Avoid saving Porto.",
            "I don’t want this remembered: I live in Porto.", "I do not want you to store Porto.",
            "Remember Porto. Actually, don’t save this.", "I don't want you to remember Porto.",
        ] {
            let parsed = memory.split(
                "OK.\n<remember>Has diabetes</remember>\n<remember>Lives in Porto</remember>\n<forget>1</forget>",
                request: request)
            #expect(parsed.change.added.isEmpty)
            #expect(parsed.change.removed.count == 1)
        }
        let unrelated = memory.split("OK.\n<remember>Has diabetes</remember>", request: "Remember my name is Alex.")
        #expect(unrelated.change.added.isEmpty)
        let pets = memory.split("OK.\n<remember>Has no pets</remember>", request: "Remember that I don’t keep pets.")
        #expect(pets.change.added.count == 1)
        for request in [
            "Please remember I have diabetes.", "Don’t forget I have diabetes.",
            "I want you to remember I have diabetes.", "I’d like you to remember I have diabetes.",
        ] {
            #expect(memory.split("OK.\n<remember>Has diabetes</remember>", request: request).change.added.count == 1)
        }
    }

    @Test(arguments: ["AI", "VR", "the", "of", "?!"])
    func unmatchedWordsSendNoChats(_ query: String) async throws {
        let planner = Replies(["<recall>\(query)</recall>", "OK."])
        let exchange = try await AssistantReply.converse(
            "What did we say about \(query)?", planner: planner, history: history, memory: .init(.on), now: now)
        #expect(exchange.recalled == 0)
        let sent = planner.sent.withLock { $0 }
        #expect(sent.count == 2)
        #expect(!sent.contains { $0.contains("Alfama") || $0.contains("Seven minutes") })
    }

    @Test func invalidSearchesStayInternal() async throws {
        let invalid = #"<recall from="2027-02-31">AI</recall>"#
        let planner = Replies([invalid, "No results."])
        let response = try await AssistantReply.converse(
            "Did we discuss AI?", planner: planner, history: history, memory: .init(.on), now: now)
        #expect(response.reply == .text("No results."))
        #expect(response.recalled == 0)
        #expect(planner.sent.withLock { $0.last?.contains("found nothing") == true })
        let twice = Replies(["<recall>AI</recall>", invalid])
        await #expect(throws: (any Error).self) {
            try await AssistantReply.converse(
                "Did we discuss AI?", planner: twice, history: history, memory: .init(.on), now: now)
        }
    }

    @Test func comparisonIsNotAMatch() throws {
        var recent = RecentDictations()
        recent.add("React vs Vue", app: "", at: now - 9 * 86400, answer: "Components.")
        let comparison = try #require(ChatRecall(reading: "<recall>Kubernetes vs Nomad</recall>"))
        #expect(comparison.search(recent.entries, now: now).isEmpty)
    }

    @Test func constrainedSearches() async throws {
        var recent = RecentDictations()
        recent.add("Air travel", app: "", at: now - 10 * 86400, answer: "Tickets.")
        recent.add("Research", app: "", at: now - 9 * 86400, answer: "AI tools.")
        let ai = try #require(ChatRecall(reading: "<recall>ai</recall>"))
        #expect(ai.search(recent.entries, now: now).map(\.text) == ["Research"])
        #expect(ChatRecall(reading: #"<recall from="2027-02-31">AI</recall>"#) == nil)
        #expect(ChatRecall(reading: #"<recall from="2027-01-08" from="2027-01-09"></recall>"#) == nil)
        let filtered = try #require(ChatRecall(reading: #"<recall from="2027-01-08">the</recall>"#))
        #expect(filtered.search(history, now: now).isEmpty)
        let planner = Replies([#"<recall from="2027-01-08"></recall>"#, "OK."])
        let response = try await AssistantReply.converse(
            "What did we discuss?", planner: planner, history: history, memory: .init(.on), now: now)
        #expect(response.recalled == 1)
        let sent = try #require(planner.sent.withLock { $0.last })
        #expect(!sent.contains("Alfama") && sent.contains("Seven minutes"))
    }

    @Test("Facts are sent only when remembering is on")
    func facts() {
        #expect(AssistantMemory(.on, about: about("Lives in Porto")).text(before: "Hi").contains("1. Lives in Porto"))
        #expect(AssistantMemory(.off, about: about("Lives in Porto")).text(before: "Hi") == "Hi")
        #expect(AssistantMemory(.privateChat, about: about("Lives in Porto")).text(before: "Hi") == "Hi")
    }

    @Test("Only a whole line on its own asks for a search")
    func reading() throws {
        #expect(ChatRecall(reading: "<recall>lisbon trip</recall>")?.words == "lisbon trip")
        #expect(ChatRecall(reading: "Sure. <recall>lisbon</recall>") == nil)
        #expect(ChatRecall(reading: "<recall></recall>") == nil)
        let dated = try #require(ChatRecall(reading: #"<recall from="2026-01-05" to="2026-01-05"></recall>"#))
        #expect(try #require(dated.to).timeIntervalSince(#require(dated.from)) == 86400)
        let gmt = try #require(ChatRecall(reading: #"<recall from="2027-01-15"></recall>"#, in: .gmt))
        #expect(try ChatRecall.day(#require(gmt.from), in: .gmt) == "2027-01-15")
        #expect(gmt.from == Date(timeIntervalSince1970: 1_799_971_200))
        #expect(ChatRecall(reading: #"<recall from="2027-02-31"></recall>"#) == nil)
    }

    @Test("A search finds the chat meant, and never repeats the conversation being held")
    func search() throws {
        let trip = try #require(ChatRecall(reading: "<recall>lisbon travel trips</recall>"))
        #expect(trip.search(history, now: now).map(\.text) == ["Plan a trip to Lisbon"])
        let hello = try #require(ChatRecall(reading: "<recall>hello</recall>"))
        #expect(hello.search(history, now: now).isEmpty)
        #expect(ChatRecall.text([]).contains("found nothing"))
    }

    @Test("Days are the user's own, not Greenwich's")
    func localDay() throws {
        let late = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 86400))
        #expect(ChatRecall.day(late, in: .gmt) == "2027-01-15")
        #expect(ChatRecall.day(late, in: try #require(TimeZone(identifier: "America/New_York"))) == "2027-01-14")
    }

    @Test("What's found fits the limit, so the count shown is the count sent")
    func fits() throws {
        var recent = RecentDictations()
        for i in 0..<8 {
            recent.add(
                "Lisbon \(i)", app: "", at: now - Double(20 - i) * 86400, answer: String(repeating: "word ", count: 400)
            )
        }
        let found = try #require(ChatRecall(reading: "<recall>lisbon</recall>")).search(recent.entries, now: now)
        #expect(!found.isEmpty && found.count < ChatRecall.most)
        #expect(ChatRecall.text(found).count { $0 == "-" } >= found.count)
        #expect(ChatRecall.text(found).count <= ChatRecall.limit + 200)
    }

    @Test("Nothing from an earlier chat is sent until the model asks, and then only what matches")
    func converse() async throws {
        let planner = Replies(["<recall>lisbon trip</recall>", "You planned three days in Alfama."])
        let got = try await AssistantReply.converse(
            "What did we plan for Lisbon?", planner: planner, history: history, memory: .init(.on), now: now)
        #expect(got.reply == .text("You planned three days in Alfama."))
        #expect(got.recalled == 1)
        let sent = planner.sent.withLock { $0 }
        #expect(sent.count == 2)
        #expect(!sent[0].contains("Alfama") && !sent[0].contains("Seven minutes"))
        #expect(sent[1].contains("Alfama") && !sent[1].contains("Seven minutes"))
    }

    @Test("A private chat never searches, and says so itself")
    func privateSearch() async throws {
        let planner = Replies(["<recall>lisbon trip</recall>"])
        let got = try await AssistantReply.converse(
            "What did we plan?", planner: planner, history: history, memory: .init(.privateChat), now: now)
        guard case .text(let words) = got.reply else { return #expect(Bool(false)) }
        #expect(words.contains("private chat"))
        #expect(got.recalled == 0)
        #expect(planner.sent.withLock { $0.count } == 1)
    }

    @Test("A second search line is never shown")
    func searchesOnce() async {
        let planner = Replies(["<recall>lisbon trip</recall>", "<recall>lisbon</recall>"])
        await #expect(throws: (any Error).self) {
            try await AssistantReply.converse(
                "What did we plan?", planner: planner, history: history, memory: .init(.on), now: now)
        }
    }

    @Test("A question cancelled before it's sent reaches no model")
    func cancelledFirst() async {
        let planner = Replies(["Alfama."])
        let history = self.history
        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try? await AssistantReply.converse(
                "What did we plan?", planner: planner, history: history, memory: .init(.on), now: now)
        }.value
        #expect(planner.sent.withLock { $0.isEmpty })
    }

    @Test("A question cancelled as the model asks for an earlier chat sends none")
    func cancelledBeforeRecall() async {
        let planner = CancelledAtTheEnd()
        let history = self.history
        await Task {
            _ = try? await AssistantReply.converse(
                "What did we plan?", planner: planner, history: history, memory: .init(.on), now: now)
        }.value
        #expect(planner.asked.withLock { $0 } == 1)
    }

    @Test("The line under an answer says what changed")
    func note() {
        let fact = AboutYou.Fact(text: "Lives in Porto")
        var note = Chat.MemoryNote(entry: 1, change: .init(added: [fact]), recalled: 2)
        #expect(note.line == "Used 2 earlier chats · Remembered: Lives in Porto")
        note.undone = true
        #expect(note.line == "Used 2 earlier chats · Undone")
        #expect(Chat.MemoryNote(entry: 1, change: .init(removed: [fact])).line == "Forgot: Lives in Porto")
    }
}

/// Asks for an earlier chat, and its question is cancelled just as that reply ends.
private final class CancelledAtTheEnd: Planner {
    let asked = Mutex(0)
    private let replied = Mutex(false)
    var provider: String { "Test" }
    var model: String { "scripted" }

    func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
        asked.withLock { $0 += 1 }
        return AsyncThrowingStream(unfolding: { [self] in
            let first = replied.withLock { replied in
                defer { replied = true }
                return !replied
            }
            if first { return "<recall>lisbon trip</recall>" }
            withUnsafeCurrentTask { $0?.cancel() }
            return nil
        })
    }
}

/// Gives one reply per turn, in order, and keeps the text it was sent.
private final class Replies: Planner {
    let replies: Mutex<[String]>
    let sent = Mutex<[String]>([])
    var provider: String { "Test" }
    var model: String { "scripted" }

    init(_ replies: [String]) { self.replies = Mutex(replies) }

    func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
        sent.withLock { $0.append(turn.text) }
        let reply = replies.withLock { $0.isEmpty ? "" : $0.removeFirst() }
        return AsyncThrowingStream { output in
            output.yield(reply)
            output.finish()
        }
    }
}
