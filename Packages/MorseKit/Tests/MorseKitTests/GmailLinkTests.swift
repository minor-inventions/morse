import Foundation
import Synchronization
import Testing

@testable import MorseDo

/// A dry run that reaches Gmail, so the planner gets `gmail` lines.
private struct GmailExecutor: CommandExecutor {
    let use: GmailUse
    var isLive: Bool { false }
    var gmail: GmailUse? { use }
    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        try await DryRunExecutor().perform(command, on: observation)
    }
}

@Suite struct GmailLinkTests {
    @Test func aSearchIsGmailsOwnAddressWithEveryWordEncoded() throws {
        let link = try GmailLink.searching("from:dana  after:2026/12/01 subject:\"design review\"")
        #expect(
            link.url.absoluteString
                == "https://mail.google.com/mail/u/0/#search/from%3Adana+after%3A2026%2F12%2F01+subject%3A%22design+review%22"
        )
        // Nothing written can leave the fragment or add to the address.
        let hostile = try GmailLink.searching("x&to=evil@example.com #y ?z=1 ünï")
        let url = hostile.url
        #expect(url.host == "mail.google.com" && url.query == nil)
        #expect(url.fragment == "search/x%26to%3Devil%40example.com+%23y+%3Fz%3D1+%C3%BCn%C3%AF")
    }

    @Test func aDraftFillsOnlyWhatItWasGiven() throws {
        let draft = try GmailLink.drafting(
            to: "ari@example.com, sam@example.org", subject: "Lunch & more", body: "Friday works.\nSee you")
        let url = draft.url
        #expect(url.absoluteString.hasPrefix("https://mail.google.com/mail/u/0/?view=cm&fs=1&to="))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.map(\.name) == ["view", "fs", "to", "su", "body"])
        #expect(items.first { $0.name == "to" }?.value == "ari@example.com,sam@example.org")
        #expect(items.first { $0.name == "su" }?.value == "Lunch & more")
        #expect(items.first { $0.name == "body" }?.value == "Friday works.\nSee you")
        #expect(!url.absoluteString.contains("&more"))

        let empty = try GmailLink.drafting(to: "", subject: "", body: "Notes")
        #expect(empty.url.absoluteString == "https://mail.google.com/mail/u/0/?view=cm&fs=1&body=Notes")
    }

    @Test func aDraftRefusesNamesForAddressesAndBodiesPastTheCap() {
        for to in ["Dana", "dana@", "a@b", "x@y.com&su=hi", "x@y.com?bcc=z@w.com"] {
            #expect(throws: LineError.self, "\(to)") { try GmailLink.drafting(to: to, subject: "Hi", body: "") }
        }
        let long = String(repeating: "a", count: GmailLink.longestBody + 1)
        #expect(throws: LineError("gmail draft's body is at most 2000 characters: write it shorter")) {
            try GmailLink.drafting(to: "", subject: "", body: long)
        }
        // Within the cap in characters, but too long once encoded.
        let wide = String(repeating: "😀", count: GmailLink.longestBody)
        #expect(throws: LineError("gmail draft is too long to open: write the body shorter")) {
            try GmailLink.drafting(to: "", subject: "", body: wide)
        }
        #expect(throws: LineError.self) { try GmailLink.drafting(to: "", subject: "one\ntwo", body: "") }
        #expect(throws: LineError.self) { try GmailLink.drafting(to: "", subject: "", body: "") }
        #expect(throws: LineError.self) { try GmailLink.searching(String(repeating: "a", count: 301)) }
        #expect(throws: LineError.self) { try GmailLink.searching("  ") }
    }

    @Test func theGrammarReadsGmailLinesAsOpens() throws {
        #expect(
            try AgentCommand.parse("gmail search \"from:dana is:unread\"")
                == .open(.gmail(.search("from:dana is:unread"))))
        #expect(
            try AgentCommand.parse("gmail draft \"\" \"Lunch\" \"Friday works.\\nAri\"")
                == .open(.gmail(.draft(to: [], subject: "Lunch", body: "Friday works.\nAri"))))
        #expect(try AgentCommand.parse("gmail draft \"ari@example.com\"").verb == "gmail")
        #expect(throws: LineError("gmail takes search or draft")) { try AgentCommand.parse("gmail send \"x\"") }
        #expect(throws: LineError.self) { try AgentCommand.parse("gmail search from:dana") }
        #expect(AgentCommand.meant("gmail sned"))
        // A line Morse writes back reads the same.
        let link = GmailLink.draft(to: ["ari@example.com"], subject: "Say \"hi\"", body: "a\nb")
        #expect(try AgentCommand.parse(link.line) == .open(.gmail(link)))
    }

    @Test func aDraftIsReadyOnlyOnceItsSeen() {
        var tally = ReplyTally()
        tally.ran(.open(.gmail(.draft(to: [], subject: "Hi", body: ""))), live: true, on: Sight(app: nil))
        #expect(tally.held(.done("Your draft is ready")) != nil)
        var search = ReplyTally()
        search.ran(.open(.gmail(.search("is:unread"))), live: true, on: Sight(app: nil))
        #expect(search.held(.done(nil)) == nil)
    }

    @Test func openingSaysWhatOpenedButNoneOfItsWords() async throws {
        let workspace = FakeWorkspace()
        let opener = Opener(workspace: workspace)
        let effect = try await opener.open(.gmail(.search("from:dana")))
        #expect(effect == "opened a Gmail search in the default browser" && !effect.contains("dana"))
        let drafted = try await opener.open(.gmail(.draft(to: ["ari@example.com"], subject: "Lunch", body: "Hi")))
        #expect(!drafted.contains("ari") && drafted.contains("not sent"))
        #expect(workspace.opened.withLock { $0 }.allSatisfy { $0.hasPrefix("https://mail.google.com/mail/u/0/") })
    }

    @Test func theGmailLinesAreThereOnlyWhenGmailIs() {
        let full = PlannerPrompt.instructions(background: true, richAnswer: false)
        #expect(PlannerPrompt.gmail(full, nil) == full && !full.contains("gmail search"))
        let first = PlannerPrompt.gmail(full, .first)
        #expect(first.contains("gmail search \"QUERY\"") && first.contains("gmail draft \"TO\""))
        #expect(first.contains("their mail is Gmail in the browser") && first.contains("Never press Send"))
        let named = PlannerPrompt.gmail(PlannerPrompt.instructions, .whenNamed)
        #expect(named.contains("When the task says Gmail") && named.contains("gmail draft \"TO\""))
        // Without the calendar the Gmail lines stay.
        #expect(PlannerPrompt.calendar(first, nil).contains("gmail search \"QUERY\""))
    }

    @Test func theRunGivesThePlannerGmailAndTheDate() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let run = AgentRun(
            task: "find Dana's email", planner: planner, observer: FixedObserver(),
            executor: GmailExecutor(use: .first))
        _ = try await run.run { _ in }
        let turn = try #require(planner.asked.withLock { $0 }.first)
        #expect(turn.instructions.contains("gmail search \"QUERY\""))
        #expect(turn.text.contains("\n\nNow: "))
    }

    @Test func theTraceLeavesOutWordsOnceGmailIsOpen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-gmail-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let trace = LiveTrace(url: folder.appendingPathComponent("trace.jsonl"))
        let replies = Mutex(["gmail search \"from:dana\"\n", "say \"Dana wrote about Budget\"\ndone \"Budget\"\n"])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                output.yield(reply)
                output.finish()
            }
        }
        let run = AgentRun(
            task: "find dana's email", planner: planner, observer: FixedObserver(),
            executor: GmailExecutor(use: .first), turns: 2, trace: trace)
        _ = try await run.run { _ in }
        let written = try String(contentsOf: trace.url, encoding: .utf8)
        #expect(!written.contains("Budget") && !written.contains("dana"))
        let lines = trace.load().compactMap(\.line)
        #expect(lines.first == "gmail (words left out)" && lines.contains("say (words left out)"))
    }
}
