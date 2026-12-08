import Foundation
import Testing

@testable import MorseCore
@testable import MorseEval

@Suite struct CleanupGateTests {
    @Test(
        "Messy speech goes to the model",
        arguments: [
            ("Um, I think we should ship it.", CleanupGate.Signal.filler),
            ("We should, uh, ship it.", .filler),
            ("Hmm, let's try the small one.", .filler),
            ("The layout is, you know, easier to read.", .filler),
            ("It was, like, really slow.", .filler),
            ("Like, we could just ship it.", .filler),
            ("The fix is, basically, a retry.", .filler),
            ("It's green, so yeah, it's ready.", .filler),
            ("We should rewr- rewrite the parser.", .filler),
            ("Send me the the slides.", .repeated),
            ("We we need to fix it.", .repeated),
            ("I think I think the second one.", .repeated),
            ("Let's meet Tuesday, no, Wednesday.", .correction),
            ("Let's meet Tuesday, no Wednesday.", .correction),
            ("Book Monday. Scratch that, Tuesday.", .correction),
            ("Send it to Sarah, I mean Priya.", .correction),
            ("Five seconds, actually ten.", .correction),
            ("The red folder, sorry, the blue one.", .correction),
            ("March, or rather April.", .correction),
            ("Call at six, wait, seven.", .correction),
            ("Check the logs, never mind.", .correction),
            ("I was going to, we should rewrite it.", .correction),
            ("We're gonna need to refactor this.", .casual),
            ("I kinda want to wait.", .casual),
            // As the speech model writes them, often with no commas at all.
            ("set the timeout to five seconds actually ten seconds", .correction),
            ("open the red folder sorry the blue folder", .correction),
            ("call me at six wait make it seven", .correction),
            ("let's meet on Tuesday. No, Wednesday at ten.", .correction),
            ("send it to Sarah I mean Priya", .correction),
            ("the fix is basically to retry the request once", .filler),
            ("I think we should, ship the update on Friday.", .filler),
            // From review: no commas at all.
            ("we should ship it on tuesday no wednesday", .correction),
            ("send it to the red folder no the blue one", .correction),
            ("it was like really slow", .filler),
            ("we need to we need to fix it", .repeated),
            ("meet on tuesday - no - wednesday", .correction),
            ("it ain’t done", .casual),
            ("Uh-huh, that works.", .filler),
            ("the new layout is, a lot easier to read.", .filler),
        ])
    func catches(text: String, signal: CleanupGate.Signal) {
        #expect(CleanupGate.signals(in: text).contains(signal))
    }

    @Test(
        "Clean speech is pasted as it is, even with words that look like fillers",
        arguments: [
            "I'd like to see the numbers first.",
            "It looks like the cache is stale.",
            "As you know, the office is closed.",
            "I'll let you know by Friday.",
            "Do you know how long it takes?",
            "There's no time to rewrite it.",
            "Wait for the build to finish.",
            "Actually, the second option is cheaper.",
            "Sorry I'm late, the train was stuck.",
            "She had had enough of it.",
            "That's what I mean.",
            "Keep it running, and I mean it.",
            "Port 80 80 is wrong.",
            "started on port eighty eighty and opened localhost five thousand",
            "Dial one one two two now.",
            "Sounds good to me.",
            "The second one is actually cheaper.",
            "We should wait.",
            "I'm sorry for the delay.",
            "No problem, I'll do it.",
            "I mean to call her tomorrow.",
            "The answer is no.",
            "SSH into the box with -i id_rsa.",
            "Build it with cargo build --release and check the size.",
            "There's no rush, take your time.",
            "We have no plans this weekend.",
            "wait for the build to finish then run the tests again",
            "",
        ])
    func leavesAlone(text: String) {
        #expect(CleanupGate.signals(in: text).isEmpty)
    }

    @Test(
        "A skipped dictation in a sentence place gets a capital and an ending",
        arguments: [
            ("the build is green", "The build is green."),
            ("Sounds good to me.", "Sounds good to me."),
            ("is it ready?", "Is it ready?"),
            ("iPhone sales are up", "iPhone sales are up."),
            ("useEffect runs twice", "useEffect runs twice."),
            ("what does this do", "What does this do?"),
            ("github.com is down", "github.com is down."),
            (" hello world", "Hello world."),
            ("", ""),
        ])
    func finished(text: String, expected: String) {
        #expect(CleanupGate.finished(text) == expected)
    }

    @Test("A long dictation always goes to the model")
    func long() {
        let text = (1...CleanupGate.longWords).map { "w\($0)" }.joined(separator: " ")
        #expect(CleanupGate.signals(in: text) == [.long])
    }

    /// evals/cleanup.json, as written: what the speech model would write if it
    /// heard every word. `just eval --set evals/cleanup.json` checks what it really hears.
    @Test("The cleanup eval set: no messy prompt skipped, and most clean ones skipped")
    func evalSet() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("evals/cleanup.json")
        let set = try TestSet.load(url)
        let messy = set.prompts.filter { $0.cleanup == "clean" }
        let clean = set.prompts.filter { $0.cleanup == "skip" }
        #expect(messy.count >= 20 && clean.count >= 20)
        for prompt in messy {
            #expect(!CleanupGate.canSkip(prompt.say ?? ""), "\(prompt.id) would be pasted without cleanup")
        }
        let skipped = clean.filter { CleanupGate.canSkip($0.say ?? "") }
        #expect(skipped.count >= clean.count * 9 / 10, "skipped \(skipped.count) of \(clean.count) clean prompts")
    }
}
