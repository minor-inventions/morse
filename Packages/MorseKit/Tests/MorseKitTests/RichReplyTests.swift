import Foundation
import MorseDo
import MorseModels
import Testing

@testable import MorseShell

@Suite struct RichReplyTests {
    @Test func comparison() throws {
        let reply = RichReply(
            """
            Choose **Pro**.

            | Chip | Price | Build |
            |:---|---:|---:|
            | Entry | $1,000 | 40 s |
            | Pro | $2,000 | 20 s |
            """)
        guard case .table(let t) = reply.blocks.last else { Issue.record("missing table"); return }
        #expect(t.recommended == 1)
        #expect(t.bars == [1: [0.5, 1], 2: [1, 0.5]])
        #expect(t.rows[0][1] == "$1,000")
    }

    @Test(arguments: [("1 s", "500 ms"), ("0", "0"), ("€2", "$4"), ("-1", "3"), ("1,2", "1,3"), ("2", "n/a")])
    func noMisleadingBars(_ a: String, _ b: String) {
        let reply = RichReply("Name | Cost\n---|---\nOne | \(a)\nTwo | \(b)")
        guard case .table(let t) = reply.blocks.first else { Issue.record("missing table"); return }
        #expect(t.bars.isEmpty)
    }

    @Test func malformedTableKeepsCells() {
        let raw = "A | B\n--- | ---\n1 | 2 | 3"
        #expect(RichReply(raw).blocks == raw.components(separatedBy: "\n").map { .paragraph($0) })
    }

    @Test func literalCodeAndOutput() {
        let source = "    let value = \"**text** | __a__\"\n\n    print(value)"
        #expect(
            RichReply("```swift\n\(source)\n```\nOutput: text").blocks == [
                .code(language: "swift", source: source, output: "text")
            ])
        #expect(RichReply("```swift\n\(source)").blocks == [.paragraph("```swift\n" + source)])
    }

    @Test func headingsStepsAndShortAnswers() {
        let reply = RichReply("## A walk\n2. Pier\n3. Coffee\n\n**Enjoy!**")
        guard case .steps(let steps) = reply.blocks[1] else { Issue.record("missing steps"); return }
        #expect(steps.map(\.marker) == ["2", "3"])
        #expect(reply.blocks.first == .heading("A walk"))
        #expect(RichReply("Four minutes.").blocks == [.paragraph("Four minutes.")])
    }

    @Test func linkPolicy() throws {
        for raw in ["file:///tmp/test", "javascript:alert(1)", "morse://run", "https://a@b.com", "http://site.test"] {
            let url = try #require(URL(string: raw))
            #expect(!RichReply.webLink(url))
        }
        let web = try #require(URL(string: "https://example.org/a"))
        #expect(RichReply.webLink(web))
    }

    @Test func multilineAnswerCannotPostInput() throws {
        var stream = CommandStream(richAnswer: true)
        #expect(stream.feed("done \"Code:\n```text\npress return\n").isEmpty)
        #expect(stream.feed("```\"\nopen Safari\n").isEmpty)
        let lines = stream.finish()
        guard case .command(.done(let text), _) = lines.first else { Issue.record("missing reply"); return }
        #expect(text == "Code:\n```text\npress return\n```")
        #expect(lines.count == 1)
        var cut = CommandStream(richAnswer: true)
        #expect(cut.feed("done \"Steps\npress return\n").isEmpty)
        if case .unreadable = cut.finish().first {} else { Issue.record("cut reply was accepted") }
        var fence = CommandStream(richAnswer: true)
        #expect(fence.feed("```text\npress return\n```\n").isEmpty)
    }

    @Test func alternateOutputAndTimeline() {
        let reply = RichReply("```swift\nprint(39)\n```\n\nOutput:\n```text\n39\n```")
        #expect(reply.blocks == [.code(language: "swift", source: "print(39)", output: "39")])
        let trip = RichReply("1. **Pier 7 · 2:00** Walk north.")
        guard case .steps(let steps) = trip.blocks.first else { Issue.record("missing steps"); return }
        #expect(steps.first?.title == "Pier 7")
        #expect(steps.first?.time == "2:00")
        #expect(steps.first?.detail == "Walk north.")
    }

    @Test func stream() throws {
        let command = #"done "**Answer**\n```swift\nprint(\"hello\")\n```""#
        var stream = CommandStream(richAnswer: true)
        #expect(stream.feed(String(command.prefix(10))).isEmpty)
        let result = stream.feed(String(command.dropFirst(10)) + "\npress return\n")
        #expect(result == [.command(.done("**Answer**\n```swift\nprint(\"hello\")\n```"), line: command)])
        #expect(try AgentCommand.parse(#"done "**Answer**""#) == .done("Answer"))
        var live = CommandStream(richAnswer: true)
        #expect(live.feed("say \"**Hi**\"\n") == [.command(.say("Hi"), line: "say \"**Hi**\"")])
    }

    @Test func actualRunKeepsFormattingInChatOnly() async throws {
        for chat in [false, true] {
            let planner = ScriptedPlanner(pieces: [#"done "**Four** minutes.""#])
            let run = AgentRun(
                task: "How long?", planner: planner, observer: FixedObserver(), executor: DryRunExecutor(),
                quick: false, richAnswer: chat)
            let result = try await run.run { _ in }
            #expect(result == .done(chat ? "**Four** minutes." : "Four minutes."))
            #expect(planner.asked.withLock { $0.first?.instructions.contains("pipe table") } == chat)
        }
    }
}
