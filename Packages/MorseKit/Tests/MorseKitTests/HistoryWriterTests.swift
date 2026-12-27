import Foundation
import MorseShell
import MorseVisuals
import Testing

@Suite @MainActor struct HistoryWriterTests {
    private let folder = TestFolder()
    private var file: HistoryFile { HistoryFile(url: folder.url.appendingPathComponent("history.json")) }

    @Test("A busy writer leaves the UI free and quit drains just the newest pending snapshot")
    func successiveTakes() async throws {
        let writer = HistoryWriter()
        let release = DispatchSemaphore(value: 0)
        await withCheckedContinuation { started in
            writer.schedule {
                #expect(!Thread.isMainThread)
                started.resume()
                #expect(release.wait(timeout: .now() + 5) == .success)
            } onFailure: {
                Issue.record("Unexpected failure")
            }
        }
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
        writer.flush()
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
        writer.flush()
        // A second take arrives while the first failure is still waiting on the main actor.
        recent.add("Still old", app: "Notes")
        writer.schedule { [file, recent] in
            try file.save(recent)
        } onFailure: {
            failures += 1
        }
        writer.invalidate()
        try file.clear()
        writer.flush()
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

    /// Run with MORSE_HISTORY_TIMING=1 just test -c release --filter HistoryWriterTests.
    /// Time only the main actor's work, using the same snapshot for both paths.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MORSE_HISTORY_TIMING"] == "1"))
    func visualHistoryTiming() throws {
        let visual = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: "Fixture", model: "Fixture")
        let writer = HistoryWriter()
        var recent = RecentDictations()
        for _ in 0..<RecentDictations.limit {
            recent.add(String(repeating: "x", count: 200), app: "Notes")
            recent.add(
                "Draw", app: "Morse", answer: String(repeating: "x", count: 2048), steps: ["Draw"], visual: visual)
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
            writer.flush()
        }
        #expect(file.load().entries.count == 1000)
        print("Visual history main actor medians, direct \(direct.sorted()[10]), queued \(queued.sorted()[10])")
    }
}
