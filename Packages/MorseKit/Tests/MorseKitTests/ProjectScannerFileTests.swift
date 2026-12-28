import Darwin
import Foundation
import Testing

@testable import MorseDictation

@Suite struct ProjectScannerFileTests {
    private let folder = TestFolder()

    @Test func skipsPipesWithoutWaitingForWriters() throws {
        try folder.write("Good.swift", "struct Good {}")
        try folder.write("Nested/Hidden.swift", "struct Hidden {}")
        for path in ["Pipe.swift", "Nested/.gitignore"] {
            let pipe = folder.url.appendingPathComponent(path)
            #expect(mkfifo(pipe.path, 0o600) == 0)
        }
        let names = ProjectScanner().scan(folder.url)
        #expect(names.files == ["Good.swift"])
        #expect(names.symbols == ["Good"])
    }

    @Test func skipsSubtreeWithSymlinkedRules() throws {
        let target = try folder.write("Rules")
        try folder.write("Nested/Hidden.swift")
        try FileManager.default.createSymbolicLink(
            at: folder.url.appendingPathComponent("Nested/.gitignore"), withDestinationURL: target)
        #expect(ProjectScanner().scan(folder.url).files == ["Rules"])
    }

    @Test func requiresCompleteRules() throws {
        try folder.write("Visible.swift")
        let rules = "#" + String(repeating: "x", count: 64 * 1024 - 1)
        try folder.write(".gitignore", rules)
        #expect(ProjectScanner().scan(folder.url).files.contains("Visible.swift"))
        try folder.write(".gitignore", rules + "\n")
        #expect(ProjectScanner().scan(folder.url).files.isEmpty)
    }
}
