import Foundation
import MorseModelCore
import Synchronization
import Testing

@testable import MorseMeetings

/// Trying again takes its turn behind the call that just ended.
extension MeetingWriterChoiceTests {
    /// A call that ended without a word in it, waiting for its microphone to close.
    func closing(_ notes: Meetings, _ gate: Gate) throws -> Meeting.ID {
        let meeting = Meeting(platform: .zoom, started: .now)
        let folder = try library.create(meeting)
        try Data().write(to: folder.mic)
        try Data().write(to: folder.call)
        notes.all.append(meeting)
        notes.write(meeting.id, after: Task { await gate.pass() })
        return meeting.id
    }

    @Test func tryingAgainWaitsItsTurnAndNothingWritesOverIt() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let first = try finished(notes: nil)
        let asked = Mutex(0)
        let (microphone, reply) = (Gate(), Gate())
        let slow = cloud("Slow") { _, _, _, _ in
            asked.withLock { $0 += 1 }
            await reply.pass()
            return "Title: Late\n## Summary\nLate."
        }
        let quick = cloud("Quick") { _, _, _, _ in MeetingNotesTests.reply }
        let notes = meetings { _ in [slow] }
        let second = try closing(notes, microphone)
        await microphone.arrived()
        #expect(notes.isPending(second) && notes.writing == nil)

        #expect(notes.canRetry(first))
        notes.retry(first.id)
        #expect(!notes.canRetry(first), "already asked")
        for _ in 0..<50 { await Task.yield() }
        #expect(asked.withLock { $0 } == 0, "still behind the other call")
        #expect(notes.rewrite(first.id, with: quick) == nil)

        await microphone.open()
        await reply.arrived()
        // The other call is written up and has let go of its turn.
        for _ in 0..<2_000
        where library.all().first(where: { $0.id == second })?.stage != .done || notes.writing == second {
            // timing-ok: a capped poll.
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(notes.writing == first.id && !notes.isPending(second))
        #expect(notes.rewrite(first.id, with: quick) == nil)
        await reply.open()
        await notes.queue?.value
        #expect(library.all().first { $0.id == first.id }?.writtenBy == "Slow")
        #expect(notes.writing == nil && notes.pending.isEmpty)
        #expect(asked.withLock { $0 } == 1)
        // Now that it's done, another model may.
        #expect(notes.rewrite(first.id, with: quick) != nil)
    }

    @Test func aRetryThatIsntAcceptedKeepsTheProblem() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished(notes: nil)
        let notes = meetings()
        await notes.rewrite(meeting.id, with: cloud { _, _, _, _ in throw CleanupError.offline })?.value
        notes.problem = "Something else"
        #expect(!notes.canRetry(meeting), "nothing could write it")
        notes.retry(meeting.id)
        #expect(notes.rewriteProblem[meeting.id] != nil && notes.problem != nil)
        #expect(notes.pending.isEmpty)
    }

    @Test func thereIsNothingToTryAgainWithoutATranscriptOrWithNotes() throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        var silent = Meeting(platform: .zoom, started: .now)
        let notes = meetings { _ in [local(working)] }
        #expect(notes.canRetry(silent), "not transcribed yet")
        silent.stage = .done
        #expect(!notes.canRetry(silent))
        #expect(!notes.canRetry(try finished()))
        #expect(notes.canRetry(try finished(notes: nil)))
    }

    @Test func deletingAMeetingLetsTheNextOneStart() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let first = try finished(notes: nil, started: .now - 60), second = try finished(notes: nil)
        let started = Gate()
        let calls = Mutex(0), stopped = Mutex(false)
        let writer = cloud { _, _, _, _ in
            guard
                calls.withLock({
                    $0 += 1; return $0
                }) == 1
            else { return MeetingNotesTests.reply }
            let opening = Task { await started.pass() }
            defer { opening.cancel() }
            // timing-ok: a fake answer that deleting the meeting cuts short.
            do { try await Task.sleep(for: .seconds(5)) } catch {
                stopped.withLock { $0 = true }
                throw error
            }
            return MeetingNotesTests.reply
        }
        let notes = meetings { _ in [writer] }
        notes.retry(first.id)
        notes.retry(second.id)
        await started.arrived()
        notes.delete(first.id)
        await notes.queue?.value
        await started.open()
        #expect(stopped.withLock { $0 }, "the request itself, not only what follows it")
        #expect(library.all().map(\.id) == [second.id])
        #expect(library.all().first?.writtenBy == "Cloud")
    }
}
