import Foundation
import Testing

@testable import MorseCore

@Suite struct ProjectNotesTests {
    @Test("Personal preferences carry across briefs and project constraints stay with their folder")
    func memory() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("notes.json")
        let first = folder.appendingPathComponent("Shop")
        let second = folder.appendingPathComponent("Other/Shop")
        let file = ProjectNotes(url: url)
        #expect(try file.load(for: first) == .init())
        #expect(!FileManager.default.fileExists(atPath: url.path))
        try file.save(.init(personal: "Prefer small changes.", project: "Keep express."), for: first)
        let fresh = ProjectNotes(url: url)
        #expect(try fresh.load(for: second) == .init(personal: "Prefer small changes."))
        #expect(try fresh.load(for: first).project == "Keep express.")
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        try fresh.save(.init(), for: first)
        #expect(try file.load(for: first) == .init())
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("A damaged file cannot silently erase other project notes")
    func unreadable() throws {
        let folder = FileManager.default.temporaryDirectory
        let url = folder.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let data = Data("bad JSON".utf8)
        try data.write(to: url)
        let file = ProjectNotes(url: url)
        #expect(throws: (any Error).self) { try file.save(.init(project: "New note"), for: folder) }
        #expect(try Data(contentsOf: url) == data)
    }
}
