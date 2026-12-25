import Foundation
import MorseShell
import Testing

/// Throwaway: how long a full history takes to write on GitHub's Mac. The next commit removes it.
@Suite struct HistoryWriteTimingTests {
    private func full(drawings: Bool) throws -> RecentDictations {
        let flow = try VisualFixture.decode(VisualFixture.drawing)
        let words = String(repeating: "Move the review to Tuesday and tell everyone. ", count: 6)
        var entries: [RecentDictations.Entry] = []
        for index in 0..<(RecentDictations.limit * 2) {
            let chat = index.isMultiple(of: 2)
            let drawn = drawings && chat && index < 270
            entries.append(
                RecentDictations.Entry(
                    id: index + 1, text: words, app: "Notes", bundleID: "com.apple.Notes",
                    date: Date.now.addingTimeInterval(-Double(index)),
                    answer: chat ? words + words : nil,
                    steps: chat ? (1...8).map { "Clicking button \($0) in the toolbar" } : nil,
                    fullTyping: chat ? [2: words] : nil,
                    visual: drawn
                        ? VisualAttachment(
                            flow: flow, provider: "Test", model: String(repeating: "a", count: 30_000)) : nil))
        }
        return RecentDictations(entries: entries)
    }

    @Test(arguments: [false, true]) func write(drawings: Bool) throws {
        let recent = try full(drawings: drawings)
        let file = HistoryFile(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? file.clear() }
        var times: [Double] = []
        for _ in 0..<20 {
            let start = ContinuousClock.now
            try file.save(recent)
            times.append((ContinuousClock.now - start) / .milliseconds(1))
        }
        times.sort()
        let size = try Data(contentsOf: file.url).count
        Issue.record(
            "TIMING drawings=\(drawings) entries=\(recent.entries.count) bytes=\(size) median=\(times[10]) ms, min=\(times[0]) ms, max=\(times[19]) ms"
        )
    }
}
