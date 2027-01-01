import Foundation
import MorseText
import Testing

@testable import MorseMeetings
@testable import MorseSearch

/// Finding meetings by what was meant. How they're ranked is tested in Core.
@MainActor
struct MeetingPrintsTests {
    /// Knows money from travel, and counts what it's asked to read.
    actor Model {
        var read = 0
        var cancelled: Bool?
        var asked = 0
        var works = true
        private var held = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        var stuck: Bool { !waiting.isEmpty }
        func hold() { held = true }
        func letGo() {
            held = false
            for one in waiting { one.resume() }
            waiting = []
        }
        private func wait() async { if held { await withCheckedContinuation { waiting.append($0) } } }
        func question(_ text: String) async throws -> [Float] {
            asked += 1
            await wait()
            return try numbers(text)
        }
        func breakDown() { works = false }
        func numbers(_ text: String) throws -> [Float] {
            struct Broken: Error {}
            guard works else { throw Broken() }
            let money = ["burn", "cash"].contains { text.contains($0) }
            return money ? [1, 0.1, 0] : [0, 0.1, 1]
        }
        func passages(_ texts: [String]) async throws -> [[Float]] {
            read += texts.count
            await wait()
            cancelled = Task.isCancelled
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
            question: { [model] in try await model.question($0) })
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
        try next.clear()
        #expect(!next.kept)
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

    /// The model is at it, and waits for `letGo`.
    func stuck() async throws {
        // timing-ok: a capped poll for work on another thread.
        for _ in 0..<1000 where await !model.stuck { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await model.stuck)
    }

    @Test func nothingComesBackAfterAClear() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let one = try meeting("Eleven months at the current burn.")
        let prints = MeetingPrints(library: library)
        await model.hold()
        prints.use([one])
        prints.use(encoder)
        try await stuck()
        let work = prints.work
        try prints.clear()
        await model.letGo()
        await work?.value
        #expect(library.folder(one.id).loadPrint() == nil)
        #expect(!prints.kept)
    }

    @Test func clearingReachesAMeetingThatCantBeRead() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let one = try meeting("Eleven months at the current burn.")
        try library.folder(one.id).save(print: [1, 2, 3])
        // Its record didn't load, so nobody names it.
        let prints = MeetingPrints(library: library)
        #expect(prints.kept)
        try prints.clear()
        #expect(library.folder(one.id).loadPrint() == nil)
    }

    @Test func whatChangesMeanwhileIsReadAgainAndADeletedOneNoMore() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        var one = try meeting("Eleven months at the current burn.")
        one.transcript = (0..<12).map { _ in
            Said(start: 0, end: 1, speaker: "Priya", text: String(repeating: "word ", count: 150))
        }
        let prints = MeetingPrints(library: library)
        await model.hold()
        prints.use([one])
        prints.use(encoder)
        try await stuck()
        let old = prints.work
        prints.use([])
        #expect(prints.work == nil)
        await model.letGo()
        await old?.value
        #expect(await model.read == 8)
        #expect(library.folder(one.id).loadPrint() == nil)
    }

    @Test func aMeetingBeingWrittenUpIsReadOnceItsDone() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        var one = try meeting("Eleven months at the current burn.")
        let prints = MeetingPrints(library: library)
        prints.use(encoder)
        prints.use([one], waiting: [one.id])
        #expect(prints.work == nil)
        one.notes = "Short of cash."
        prints.use([one], waiting: [one.id])
        prints.use([one])
        await made(prints)
        #expect(await model.read == 1)
    }

    @Test func oneWordDoesntAskTheModel() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let all = [try meeting("Eleven months at the current burn.")]
        let prints = MeetingPrints(library: library)
        prints.use(all)
        prints.use(encoder)
        await made(prints)
        let finder = MeetingFinder(sleeper: clock)
        finder.use(all, prints: prints)
        try await search(finder, "burn")
        #expect(finder.lines.count == 1)
        #expect(await model.asked == 0)
    }

    @Test(arguments: [true, false])
    func clearingReportsAnInaccessibleFolderAndCanRetry(root: Bool) throws {
        let files = FileManager.default
        defer { try? files.removeItem(at: library.root) }
        let one = library.folder(try meeting("Porto").id)
        let other = library.folder(try meeting("Paris").id)
        try one.save(print: [1])
        try other.save(print: [2])
        let path = root ? library.root.path : one.url.path
        try files.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path) }
        let prints = MeetingPrints(library: library)
        #expect(prints.kept)
        #expect(throws: (any Error).self) { try prints.clear() }
        #expect(prints.kept)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        #expect(one.loadPrint() == [1])
        if !root { #expect(other.loadPrint() == nil) }
        try prints.clear()
        #expect(!prints.kept)
        #expect(one.loadPrint() == nil)
        #expect(other.loadPrint() == nil)
    }

    @Test(arguments: [true, false])
    func clearCanRetryAfterEitherFolderIsLocked(lockSettings: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = TestFolder()
        let files = LocalFiles(directory: settings.url)
        try #require(files.setEnabled(true))
        await files.wait()
        #expect(!files.configured)
        let one = library.folder(try meeting("Porto").id)
        try one.save(print: [1])
        let prints = MeetingPrints(library: library)
        let manager = FileManager.default
        let path = lockSettings ? settings.url.path : one.url.path
        try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)
        defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path) }
        files.clear { try prints.clear() }
        await files.wait()
        #expect(files.clearFailure == (lockSettings ? .settings : .deletion))
        #expect(files.enabled == lockSettings)
        #expect(prints.kept)
        #expect(one.loadPrint() == [1])
        let reopened = LocalFiles(directory: settings.url)
        await reopened.wait()
        #expect(reopened.enabled == lockSettings)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        files.clear { try prints.clear() }
        #expect(files.clearFailure == nil)
        await files.wait()
        let afterRetry = LocalFiles(directory: settings.url)
        await afterRetry.wait()
        #expect(!afterRetry.enabled)
        #expect(!prints.kept)
        #expect(one.loadPrint() == nil)
    }

    @Test func clearingAnEmptyLibraryOrAMeetingWithoutAPrintSucceeds() throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let prints = MeetingPrints(library: library)
        #expect(!prints.kept)
        try prints.clear()
        _ = try meeting("Porto")
        #expect(!MeetingPrints(library: library).kept)
        try prints.clear()
        #expect(!prints.kept)
    }

    @Test func modelReadinessDoesntChangeWhichMeetingReturnOpens() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let all = [try meeting("Paris travel costs"), try meeting("Porto travel costs")]
        let prints = MeetingPrints(library: library)
        let finder = MeetingFinder(sleeper: clock)
        finder.use(all, prints: prints)
        try await search(finder, "travel costs")
        finder.handle(.down)
        let picked = try #require(finder.chosenLine)
        #expect(finder.chosen == 1)
        prints.use(encoder)
        finder.use(all, prints: prints)
        finder.handle(.submit)
        #expect(finder.outcome == .line(picked))
    }

    @Test(arguments: [true, false])
    func clearingBeforeWordsArriveDoesntAskTheModel(erase: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let all = [try meeting("Eleven months at the current burn.")]
        let prints = MeetingPrints(library: library)
        prints.use(all)
        prints.use(encoder)
        await made(prints)
        let finder = MeetingFinder(sleeper: clock)
        finder.use(all, prints: prints)
        finder.handle(.typed("when are we out of cash"))
        finder.handle(.submit)
        let search = try #require(finder.search)
        if erase { finder.handle(.typed("")) }
        try prints.clear()
        // The view may not have delivered the revision change yet.
        if erase { finder.use(all, prints: prints) }
        await search.value
        #expect(await model.asked == 0)
        #expect(!finder.searching)
        #expect(finder.lines.isEmpty)
    }

    @Test func aQuestionFindsAMeetingOnceItsPrintIsReady() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let all = [try meeting("Eleven months at the current burn.")]
        let prints = MeetingPrints(library: library)
        prints.use(all)
        let finder = MeetingFinder(sleeper: clock)
        finder.use(all, prints: prints)
        try await search(finder, "when are we out of cash")
        #expect(finder.lines.isEmpty)
        await model.hold()
        prints.use(encoder)
        finder.use(all, prints: prints)
        await finder.search?.value
        let before = prints.revision
        await model.letGo()
        await made(prints)
        #expect(prints.revision != before)
        finder.use(all, prints: prints)
        await finder.search?.value
        #expect(finder.lines.map(\.meeting) == [all[0].id])
        #expect(await model.asked == 1)
        #expect(await model.read == 2)
    }

    @Test(arguments: [true, false])
    func warmUpStopsWhenTheWindowClosesOrSearchIsDisabled(close: Bool) async throws {
        let prints = MeetingPrints(library: library)
        let finder = MeetingFinder(sleeper: clock)
        await model.hold()
        prints.use(encoder)
        finder.use([], prints: prints)
        try await stuck()
        if close {
            finder.stop()
        } else {
            prints.use(nil as MeetingEncoder?)
            finder.use([], prints: prints)
        }
        await model.letGo()
        // timing-ok: a capped poll for the held warm-up to resume.
        for _ in 0..<1000 where await model.cancelled == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await model.cancelled == true)
    }

    @Test func aClearEndsASearchByMeaning() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let all = [try meeting("Eleven months at the current burn.")]
        let prints = MeetingPrints(library: library)
        prints.use(all)
        prints.use(encoder)
        await made(prints)
        let finder = MeetingFinder(sleeper: clock)
        finder.use(all, prints: prints)
        // The warm-up first, so it isn't what gets held.
        // timing-ok: a capped poll for work on another thread.
        for _ in 0..<1000 where await model.read < 2 { try await Task.sleep(for: .milliseconds(5)) }
        await model.hold()
        finder.handle(.typed("when are we out of cash"))
        try await clock.waitForTimers(1)
        clock.advance(by: .milliseconds(120))
        try await stuck()
        try prints.clear()
        await model.letGo()
        // timing-ok: a capped poll for a search on another thread.
        for _ in 0..<1000 where finder.searching { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!finder.searching)
        #expect(finder.lines.isEmpty)
    }
}
