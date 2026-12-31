import Foundation
import MorseShell
import Testing

@Suite @MainActor struct HistoryWriterTests {
    private let folder = TestFolder()
    private var file: HistoryFile { HistoryFile(url: folder.url.appendingPathComponent("history.json")) }

    /// Hold the first write until the test releases it. A busy main actor can
    /// take longer than the simulated disk stall to resume on a CI runner.
    private func startBlockedWrite(on writer: HistoryWriter) async -> DispatchSemaphore {
        let release = DispatchSemaphore(value: 0)
        await withCheckedContinuation { started in
            writer.schedule {
                started.resume()
                guard !Thread.isMainThread else {
                    Issue.record("History writes must run off the main thread")
                    return
                }
                release.wait()
            } onFailure: {
                Issue.record("Unexpected failure")
            }
        }
        return release
    }

    @Test("A busy writer leaves the UI free and quit drains just the newest pending snapshot", .timeLimit(.minutes(1)))
    func successiveTakes() async throws {
        let writer = HistoryWriter()
        let release = await startBlockedWrite(on: writer)
        var recent = RecentDictations()
        recent.add("First", app: "Notes")
        writer.schedule {
            Issue.record("Superseded snapshot ran")
        } onFailure: {
            Issue.record("Unexpected failure")
        }
        recent.add("Second", app: "Mail", at: .now + 1)
        writer.schedule { [file, recent] in
            try file.save(recent)
        } onFailure: {
            Issue.record("Unexpected failure")
        }
        release.signal()
        #expect(await writer.flush())
        #expect(file.load().entries.map(\.text) == ["Second", "First"])
    }

    @Test("Clearing waits out old writes and invalidates their errors before a new session")
    func clearAndRetry() async throws {
        let writer = HistoryWriter()
        var recent = RecentDictations()
        recent.add("Old", app: "Notes")
        var failures = 0
        writer.schedule { [file, recent] in
            try file.save(recent)
            throw CocoaError(.fileWriteUnknown)
        } onFailure: {
            failures += 1
        }
        #expect(await writer.flush() == false)
        // A second take arrives before clearing.
        recent.add("Still old", app: "Notes")
        writer.schedule { [file, recent] in
            try file.save(recent)
        } onFailure: {
            failures += 1
        }
        writer.invalidate()
        try file.clear()
        #expect(await writer.flush())
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        await withCheckedContinuation { failed in
            writer.schedule {
                throw CocoaError(.fileWriteUnknown)
            } onFailure: {
                failures += 1
                failed.resume()
            }
        }
        #expect(failures == 1)
        recent.removeAll()
        recent.add("New", app: "Notes")
        writer.invalidate()
        try file.save(recent)
        #expect(file.load().entries.map(\.text) == ["New"])
    }

    @Test("Quit sees a failed final write before its UI callback and can retry the latest snapshot")
    func retryBeforeQuit() async {
        let writer = HistoryWriter()
        writer.schedule {
            throw CocoaError(.fileWriteUnknown)
        } onFailure: {
            Issue.record("Quit already owns the warning")
        }
        #expect(await writer.flush() == false)
        #expect(await writer.flush() == false)
        var recent = RecentDictations()
        recent.add("Last take", app: "Notes")
        writer.schedule { [file, recent] in
            try file.save(recent)
        } onFailure: {
            Issue.record("Unexpected failure")
        }
        #expect(await writer.flush())
        #expect(file.load().entries.map(\.text) == ["Last take"])
    }

    @Test("A stuck write offers a way out and a later successful drain clears the warning", .timeLimit(.minutes(1)))
    func stalledWrite() async {
        let writer = HistoryWriter()
        let release = await startBlockedWrite(on: writer)
        #expect(await writer.flush(timeout: .milliseconds(5)) == false)
        release.signal()
        #expect(await writer.flush())
    }

    /// History as a version with the Assistant left it: 500 dictations and 200 chats, all from this week.
    private func mixedArchive() throws -> RecentDictations {
        let now = Date.now.timeIntervalSinceReferenceDate
        let words = String(repeating: "x", count: 200)
        let said = (0..<RecentDictations.limit).map { i in
            ["id": i, "text": words, "app": "Notes", "date": now - Double(i) * 60] as [String: Any]
        }
        let asked = (0..<200).map { i in
            [
                "id": 1000 + i, "text": words, "app": "", "date": now - Double(i) * 90, "answer": words,
                "steps": ["Opening Notes", "Typing “\(words)”"], "fullTyping": ["1": "Typing “\(words)”"],
            ] as [String: Any]
        }
        let rows = try JSONSerialization.data(withJSONObject: said + asked)
        try folder.write("history.json", String(decoding: rows, as: UTF8.self))
        return file.load()
    }

    private func rowsOnDisk() throws -> (dictations: Int, chats: Int) {
        let rows = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [[String: Any]])
        let chats = rows.count { $0["answer"] is String }
        return (rows.count - chats, chats)
    }

    @Test("Saving a full history from before the Assistant was removed keeps every dictation and chat")
    func mixedHistory() async throws {
        let writer = HistoryWriter()
        let recent = try mixedArchive()
        try FileManager.default.removeItem(at: file.url)
        writer.schedule { [file] in
            try file.save(recent)
        } onFailure: {
            Issue.record("Unexpected failure")
        }
        #expect(await writer.flush())
        #expect(try rowsOnDisk() == (RecentDictations.limit, 200))
    }

    /// Run with MORSE_HISTORY_TIMING=1 just test -c release --filter HistoryWriterTests.
    /// Time only the main actor's work, using the same snapshot for both paths.
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["MORSE_HISTORY_TIMING"] == "1"),
        arguments: [false, true])
    func historyTiming(mixed: Bool) async throws {
        let writer = HistoryWriter()
        var recent = RecentDictations()
        if mixed {
            recent = try mixedArchive()
        } else {
            for _ in 0..<RecentDictations.limit {
                recent.add(String(repeating: "x", count: 200), app: "Notes")
            }
        }
        var direct = [Duration]()
        var queued = [Duration]()
        for _ in 0..<21 {
            direct.append(try ContinuousClock().measure { try file.save(recent) })
            let elapsed = ContinuousClock().measure {
                writer.schedule { [file, recent] in
                    try file.save(recent)
                } onFailure: {
                    Issue.record("Unexpected failure")
                }
            }
            queued.append(elapsed)
            #expect(await writer.flush())
        }
        #expect(try rowsOnDisk() == (RecentDictations.limit, mixed ? 200 : 0))
        print(
            "History main actor medians, \(mixed ? "mixed" : "dictations"), direct \(direct.sorted()[10]), queued \(queued.sorted()[10])"
        )
    }
}
