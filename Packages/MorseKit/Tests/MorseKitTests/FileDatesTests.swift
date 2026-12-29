#if os(macOS)
    import Foundation
    import Testing

    @testable import MorseSearch

    @Suite struct FileDatesTests {
        private let store = TestFolder()

        /// Spotlight has no dates for new test files, so use apps that come with every Mac.
        private var apps: [URL] {
            get throws {
                try FileManager.default.contentsOfDirectory(
                    at: URL(fileURLWithPath: "/System/Applications"), includingPropertiesForKeys: nil
                ).sorted { $0.path < $1.path }
            }
        }

        @Test("Dates asked for together match the ones asked for alone, in the same order, also for deleted files")
        func together() throws {
            let there = try (0..<5).map { try store.write("Docs/\($0).md") }
            let urls = try apps.flatMap { [$0, $0.appendingPathExtension("gone")] } + there
            for count in [0, 1, 3, 4, 5, urls.count] {
                let some = Array(urls.prefix(count))
                #expect(FileTree.used(some) == some.map { FileTree.used($0) })
            }
        }

        @Test("Reading ahead visits every file once, parents first, and stays out of excluded folders")
        func readsAhead() throws {
            for n in 0..<150 { try store.write("Docs/\(n % 7)/\(n).md") }
            for n in 0..<150 { try store.write("Docs/Private/\(n).md") }
            let docs = store.url.appending(path: "Docs", directoryHint: .isDirectory).resolvingSymlinksInPath()
            var scope = FileScope(folders: [docs], enabled: true)
            scope.exclusions = [docs.appending(path: "Private", directoryHint: .isDirectory)]
            let files = try #require(FileManager.default.enumerator(at: docs, includingPropertiesForKeys: nil))
            var walk = FileWalk(docs, files, scope)
            var seen: [String] = []
            while let item = try walk.next() {
                #expect(seen.isEmpty || seen.contains(item.url.deletingLastPathComponent().path))
                seen.append(item.url.path)
            }
            #expect(seen.count == 158)
            #expect(Set(seen).count == 158)
        }
    }
#endif
