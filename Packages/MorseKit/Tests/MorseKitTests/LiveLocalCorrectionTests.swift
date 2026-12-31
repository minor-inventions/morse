import Foundation
import MorseCore
import Synchronization
import Testing

@testable import MorseDictation
@testable import MorseModels
@testable import MorseSpeech

/// Spoken corrections through the models on this Mac, printing each raw reply and which
/// check would refuse it, so a rejected cleanup shows why. Made-up sentences only. Runs only
/// with MORSE_LIVE_CORRECTIONS=1 (`just test-corrections`); MORSE_TEXT_STORE moves the
/// downloaded model's folder, as for `just eval`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_CORRECTIONS"] == "1"), .serialized)
struct LiveLocalCorrectionTests {
    /// As Parakeet writes them, and what cleanup should paste.
    static let corrections: [(said: String, expected: String)] = [
        ("Send the draft to Priya, no, to Marcus before lunch.", "Send the draft to Marcus before lunch."),
        ("The call moved to three, make that four thirty.", "The call moved to four thirty."),
        ("Book the room for Monday, I meant Thursday morning.", "Book the room for Thursday morning."),
        ("Let's meet on Tuesday, no, on Wednesday at ten.", "Let's meet on Wednesday at ten."),
        ("Send it to Sarah, I mean Priya, she owns that page.", "Send it to Priya, she owns that page."),
        ("Set the timeout to five seconds, actually ten seconds.", "Set the timeout to ten seconds."),
        ("Open the red folder, sorry, the blue folder.", "Open the blue folder."),
        ("We'll launch in March, or rather early April.", "We'll launch in early April."),
        ("Call me at six, wait, make it seven.", "Call me at seven."),
        ("Book the flight for Monday. Scratch that, book it for Tuesday.", "Book the flight for Tuesday."),
        ("Invite Dana and Lee, no, Dana and Sam to the review.", "Invite Dana and Sam to the review."),
        ("Move the deadline to the fifth, no, the fifteenth.", "Move the deadline to the fifteenth."),
        ("Reply to Alex, sorry, to Alexis, and copy the team.", "Reply to Alexis, and copy the team."),
        ("Order twelve, no, twenty boxes of paper.", "Order twenty boxes of paper."),
        ("Put it in the shared drive, actually in my documents folder.", "Put it in my documents folder."),
    ]

    @Test func downloaded() async throws {
        let store = ProcessInfo.processInfo.environment["MORSE_TEXT_STORE"].map { URL(fileURLWithPath: $0) }
        let helper = try #require(ProcessInfo.processInfo.environment["MORSE_CLEANER"])
        let engine = OpenWhispr(store: store ?? CohereSpeech.store, helper: URL(fileURLWithPath: helper))
        try #require(engine.isInstalled, "OpenWhispr isn't downloaded")
        await engine.prewarm()
        await run(LocalCleanup(model: .downloaded, engine: engine))
    }

    /// Instructions read ahead against read with every request: the same raw replies, sooner.
    @Test func instructionsReadAhead() async throws {
        let store = ProcessInfo.processInfo.environment["MORSE_TEXT_STORE"].map { URL(fileURLWithPath: $0) }
        let every = DownloadedText(store: store ?? CohereSpeech.store)
        let ahead = DownloadedText(store: store ?? CohereSpeech.store)
        try #require(every.isInstalled, "Gemma 4 E2B isn't downloaded")
        let instructions = LocalCleanup(name: TextWeights.standard.name, engine: ahead, examples: true).instructions
        await every.prewarm()
        await ahead.prewarm(instructions: instructions)
        var times: [Bool: [Int]] = [:]
        // The last is past Gemma's 512-token sliding window.
        let sentences = Self.corrections.map(\.said)
        for (index, said) in (sentences + [sentences.joined(separator: " ")]).enumerated() {
            var replies: [String] = []
            // Turns alternate, so neither engine always runs on the warmer GPU.
            for readAhead in index.isMultiple(of: 2) ? [false, true] : [true, false] {
                let reply = Mutex("")
                let started = ContinuousClock.now
                try await (readAhead ? ahead : every).generate(
                    instructions: instructions, prompt: CleanupPrompt.message(said), limit: 512
                ) { piece in reply.withLock { $0 += piece } }
                times[readAhead, default: []].append(started.duration(to: .now).milliseconds)
                replies.append(reply.withLock { $0 })
            }
            #expect(replies[0] == replies[1])
        }
        let medians = times.mapValues { $0.sorted()[$0.count / 2] }
        let (whole, reused) = (try #require(medians[false]), try #require(medians[true]))
        print("read every time: median \(whole) ms; read ahead: median \(reused) ms")
        // About half when measured. A quarter less is more than noise.
        #expect(reused * 4 < whole * 3, "the instructions weren't reused")
    }

    @Test func apple() async throws {
        let engine = try #require(LocalTextModel.makeAppleEngine(), "no Apple Intelligence")
        try #require(engine.isInstalled, "Apple Intelligence is off")
        await engine.prewarm()
        await run(LocalCleanup(model: .apple, engine: engine))
    }

    /// The app's order: `LocalCleanup.clean` checks the raw reply, then the pipeline trims it.
    private func run(_ base: LocalCleanup) async {
        var cleanup = base
        let raw = Refused()
        cleanup.refused = { reply in raw.reply.withLock { $0 = reply } }
        var right = 0
        var pasted = 0
        for (said, expected) in Self.corrections {
            raw.reply.withLock { $0 = nil }
            let started = ContinuousClock.now
            let wrote: String
            var refused: [String] = []
            do {
                let reply = try await cleanup.clean(said) {}
                wrote = Pipeline.trimmed(reply)
                if Pipeline.adds(wrote, to: said) || Pipeline.addsHidden(wrote, to: said) { refused.append("adds") }
                if let change = MeaningGuard.change(from: said, to: wrote) { refused.append("meaning: \(change)") }
            } catch {
                guard let reply = raw.reply.withLock({ $0 }) else {
                    print("\(cleanup.name): \(said)\n  error: \(error)")
                    continue
                }
                wrote = reply
                refused.append("keepsLocalContent")
            }
            let took = started.duration(to: .now).milliseconds
            let isRight = Self.plain(wrote) == Self.plain(expected)
            if refused.isEmpty { pasted += 1 }
            if refused.isEmpty && isRight { right += 1 }
            let verdict =
                refused.isEmpty
                ? (isRight ? "pasted, right" : "pasted, wrong") : "refused: " + refused.joined(separator: ", ")
            print("\(cleanup.name), \(took) ms: \(said)\n  wrote: \(wrote)\n  \(verdict)")
        }
        print("\(cleanup.name): \(right) of \(Self.corrections.count) right and pasted, \(pasted) pasted")
    }

    final class Refused: Sendable { let reply = Mutex<String?>(nil) }

    /// Words only, lowercased: "Let's meet on Wednesday." and "let's meet on wednesday" match.
    static func plain(_ text: String) -> [Substring] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }
    }
}
