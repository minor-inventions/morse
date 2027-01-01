import Foundation
import MorseText
import Testing

@testable import MorseMeetings

/// Finding meetings by what was meant. How they're ranked is tested in Core.
@MainActor
struct MeetingPrintsTests {
    /// Knows money from travel, and counts what it's asked to read.
    actor Model {
        var read = 0
        var works = true
        func breakDown() { works = false }
        func numbers(_ text: String) throws -> [Float] {
            struct Broken: Error {}
            guard works else { throw Broken() }
            let money = ["burn", "cash"].contains { text.contains($0) }
            return money ? [1, 0.1, 0] : [0, 0.1, 1]
        }
        func passages(_ texts: [String]) throws -> [[Float]] {
            read += texts.count
            return try texts.map(numbers)
        }
    }

    let clock = ManualClock()
    let model = Model()
    let library = MeetingLibrary(
        root: FileManager.default.temporaryDirectory.appending(path: "prints-\(UUID().uuidString)"))

    var encoder: MeetingEncoder {
        MeetingEncoder(
            model: "one", passages: { [model] in try await model.passages($0) },
            question: { [model] in try await model.numbers($0) })
    }

    func meeting(_ text: String) throws -> Meeting {
        var meeting = Meeting(platform: nil, started: .now)
        meeting.stage = .done
        meeting.transcript = [Said(start: 5, end: 9, speaker: "Priya", text: text)]
        _ = try library.create(meeting)
        return meeting
    }

    func made(_ prints: MeetingPrints) async { while let work = prints.work { await work.value } }

    func search(_ finder: MeetingFinder, _ text: String) async throws {
        finder.handle(.typed(text))
        try await clock.waitForTimers(1)
        clock.advance(by: .milliseconds(120))
        // timing-ok: a capped poll for a search on another thread.
        for _ in 0..<1000 where finder.searching { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!finder.searching)
    }

    @Test func aQuestionInOtherWordsFindsItsMeeting() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let all = [try meeting("Porto is cheaper."), try meeting("Eleven months at the current burn.")]
        let prints = MeetingPrints(library: library)
        prints.use(all)
        prints.use(encoder)
        await made(prints)
        let finder = MeetingFinder(sleeper: clock)
        finder.use(all, prints: prints)
        try await search(finder, "when are we out of cash")
        #expect(finder.lines.map(\.meeting) == [all[1].id])
        #expect(finder.lines.first?.text == "Eleven months at the current burn.")
        // Without the model, words still count.
        await model.breakDown()
        try await search(finder, "Porto is how much")
        #expect(finder.lines.map(\.meeting) == [all[0].id])
    }

    @Test func aPrintIsMadeOnceAndAgainWhenTheMeetingChanges() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        var one = try meeting("Eleven months at the current burn.")
        let first = MeetingPrints(library: library)
        first.use([one])
        first.use(encoder)
        await made(first)
        #expect(await model.read == 1)
        // The next launch.
        let next = MeetingPrints(library: library)
        next.use([one])
        next.use(encoder)
        await made(next)
        #expect(await model.read == 1)
        #expect(next.prints(of: [one]).first??.isEmpty == false)
        one.transcript[0].text = "Ten months at the current burn."
        #expect(next.prints(of: [one]) == [nil])
        next.use([one])
        await made(next)
        #expect(await model.read == 2)
        next.clear()
        #expect(library.folder(one.id).loadPrint() == nil)
        #expect(FileManager.default.fileExists(atPath: library.root.appending(path: one.id.uuidString).path))
    }

    @Test func aDeletedMeetingLeavesNothing() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let one = try meeting("Eleven months at the current burn.")
        let prints = MeetingPrints(library: library)
        try FileManager.default.removeItem(at: library.root.appending(path: one.id.uuidString))
        prints.use([one])
        prints.use(encoder)
        await made(prints)
        #expect(!FileManager.default.fileExists(atPath: library.root.appending(path: one.id.uuidString).path))
    }
}
