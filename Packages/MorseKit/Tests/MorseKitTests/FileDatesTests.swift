#if os(macOS)
    import CoreServices
    import Foundation
    import Synchronization
    import Testing

    @testable import MorseSearch

    @Suite struct FileDatesTests {
        private let store = TestFolder()

        @Test("A file deleted before Spotlight is asked doesn't crash the batch or shift its neighbors' dates")
        func deletedInBatch() throws {
            let there = try (0..<3).map { try store.write("Docs/\($0).md") }
            let urls = there.flatMap { [$0, $0.appendingPathExtension("gone")] }
            #expect(FileTree.used(urls) == urls.map { FileTree.used($0) })
            #expect(FileTree.used([there[0].appendingPathExtension("gone")]) == [0])
        }

        @Test("Spotlight's batched dates are read in both row shapes, and asked for one by one otherwise")
        func batchedDates() {
            let urls = (0..<6).map { URL(fileURLWithPath: "/\($0)") }
            let name = kMDItemLastUsedDate as String
            let date = Date(timeIntervalSince1970: 5)
            let rows: [Any] = [[name: date], [String: Any](), [date], [NSNull()], NSNull(), [name: "odd"]]
            let alone = Mutex<[URL]>([])
            func ask(_ url: URL) -> Double {
                alone.withLock { $0.append(url) }
                return 9
            }
            #expect(FileTree.used(urls, rows: rows, alone: ask) == [5, 0, 5, 0, 9, 9])
            #expect(alone.withLock { $0 } == Array(urls.suffix(2)))
            #expect(FileTree.used(urls, rows: nil, alone: ask) == Array(repeating: 9, count: 6))
            #expect(FileTree.used(urls, rows: [], alone: ask) == Array(repeating: 9, count: 6))
        }
    }
#endif
