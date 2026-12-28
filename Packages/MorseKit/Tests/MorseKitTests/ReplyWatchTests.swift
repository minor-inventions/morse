import Foundation
import Synchronization
import Testing

@testable import MorseDictation
@testable import MorseModels

/// Stopping a reply early must never change what's pasted: only a reply the finished check refuses may stop.
@Suite struct ReplyWatchTests {
    @Test("No reply the check accepts is ever stopped, however it arrives", arguments: 0..<8)
    func neverStopsAnAcceptedReply(seed: UInt64) {
        var pairs = MadeUpReplies(seed: seed)
        var (accepted, corrected, stopped) = (0, 0, 0)
        for _ in 0..<700 {
            let (said, reply, fixes) = pairs.next()
            // By letter, so every prefix is tried, then in pieces of a model's size.
            let ways = [reply.unicodeScalars.map { String($0) }, pairs.pieces(of: reply)]
            if Self.accepts(said, reply) {
                accepted += 1
                corrected += fixes ? 1 : 0
                for pieces in ways {
                    #expect(Self.stop(pieces, said: said) == nil, "said: \(said)\nreply: \(reply)")
                }
            } else if let read = Self.stop(ways[0], said: said) {
                stopped += 1
                // Whatever else the model could have written after the stop is refused too.
                let start = ways[0].prefix(read).joined()
                for _ in 0..<4 {
                    let other = pairs.reply(to: said)
                    let rest = other.dropFirst(pairs.chance(2) ? start.count : pairs.number(other.count + 1))
                    #expect(!Self.accepts(said, start + rest), "said: \(said)\nreply: \(start + rest)")
                }
            }
        }
        // The pairs reach both sides of the check.
        #expect(accepted > 150 && corrected > 30 && stopped > 100, "\(accepted) \(corrected) \(stopped)")
    }

    @Test(
        "What later words can still repair is left alone",
        arguments: [
            // A repeat of up to four words, a filler and a split word look wrong until they're finished.
            ("we need to go home now", "we need to go we need to go home now"),
            ("it was fine, like, really", "it was, like, fine, really"),
            ("the plan is ready today", "the plan, you know, is ready today"),
            ("ship the readme today", "ship the read- readme today"),
            // The kept part of a correction can be the start of what was said, then skip ahead.
            ("Call Ann at noon. Scratch that, email her at six today.", "Email her at six today."),
            ("call me at six, wait, make it seven on Friday", "Call me at seven on Friday."),
            ("send it to Sarah, I mean Priya", "\n Send it to Priya. "),
            // The check drops the space first, which leaves this vowel sign a letter of its own.
            ("\u{93F}we need to go home now", " \u{93F}we need to go home now"),
        ])
    func repairable(said: String, reply: String) {
        #expect(Self.accepts(said, reply))
        #expect(Self.stop(reply.unicodeScalars.map { String($0) }, said: said) == nil)
    }

    /// Six words are enough: the wrong one, the four after it that rule out a repeat, and the one being written.
    @Test("A lost word stops the model within six words, not at the end", arguments: [3, 60, 180])
    func stopsSoon(dropped: Int) async {
        let words = (0..<200).map { "word\($0)" }
        var kept = words
        kept.remove(at: dropped)
        let engine = Writer(pieces: kept.enumerated().map { ($0.offset == 0 ? "" : " ") + $0.element })
        await #expect(throws: CleanupError.unusable) {
            try await LocalCleanup(model: .downloaded, engine: engine).clean(words.joined(separator: " "))
        }
        #expect(engine.written.withLock { $0 } == dropped + 6)
    }

    @Test("A good reply is written to its end and pasted whole")
    func finishes() async throws {
        let engine = Writer(pieces: ["Call", " me", " at", " sev", "en", " on", " Friday", "."])
        let reply = try await LocalCleanup(model: .downloaded, engine: engine)
            .clean("um call me at six, wait, make it seven on Friday")
        #expect(reply == "Call me at seven on Friday.")
        #expect(engine.written.withLock { $0 } == 8)
    }

    /// Writes its pieces until told to stop, counting them.
    final class Writer: LocalTextEngine {
        let isInstalled = true
        let pieces: [String]
        let written = Mutex(0)
        init(pieces: [String]) { self.pieces = pieces }
        func prewarm() async {}
        func generate(
            instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) throws -> Void
        ) async throws {
            for piece in pieces {
                written.withLock { $0 += 1 }
                try receive(piece)
            }
        }
    }

    static func accepts(_ said: String, _ reply: String) -> Bool {
        CleanupGate.keepsLocalContent(from: said, to: reply.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// How many pieces were read when the watch gave up, or nil if it never did.
    static func stop(_ pieces: [String], said: String) -> Int? {
        var watch = ReplyWatch(said: said)
        return pieces.firstIndex { watch.isLost(adding: $0) }.map { $0 + 1 }
    }
}
