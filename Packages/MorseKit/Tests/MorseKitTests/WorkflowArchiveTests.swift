import Foundation
import MorseDo
import Testing

@testable import MorseShell

@MainActor @Suite struct WorkflowArchiveTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var archive: WorkflowArchive { WorkflowArchive(url: folder.appendingPathComponent("recipes.json")) }
    private let first = WorkflowArchive.Recipe(Workflow(apps: ["Notes", "Calendar"], site: "github")!)
    private let second = WorkflowArchive.Recipe(Workflow(apps: ["Calendar", "Notes"], site: "youtube")!)
    private let third = WorkflowArchive.Recipe(Workflow(apps: ["Maps"], site: nil)!)

    @Test func revisions() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try archive.remember(first, named: "morning", replacing: nil)
        let original = try #require(archive.read()["morning"])
        try archive.remember(second, named: "morning", replacing: original)
        let edited = try #require(archive.read()["morning"])
        #expect(edited.previous == first)
        try archive.remember(second, named: "morning", replacing: edited)
        #expect(try archive.read()["morning"] == edited)
        try archive.remember(third, named: "morning", replacing: edited)
        let latest = try #require(archive.read()["morning"])
        #expect(latest.previous == second)
        #expect(throws: WorkflowArchive.Problem.changed) { try archive.restore("morning", reviewed: edited) }
        try archive.restore("morning", reviewed: latest)
        let restored = try #require(archive.read()["morning"])
        #expect(restored.current == second)
        #expect(restored.previous == third)
        try archive.forget("morning", reviewed: restored)
        #expect(!FileManager.default.fileExists(atPath: archive.url.path))
    }

    @Test func ownerOnly() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try archive.remember(first, named: "work", replacing: nil)
        let attributes = try FileManager.default.attributesOfItem(atPath: archive.url.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: archive.url))
        let file = try #require(json as? [String: Any])
        let entries = try #require(file["entries"] as? [String: [String: [String: Any]]])
        let recipe = try #require(entries["work"]?["current"])
        #expect(Set(recipe.keys) == ["apps", "search"])
        #expect(recipe["apps"] as? [String] == ["Notes", "Calendar"])
        #expect(recipe["search"] as? String == "github")
        try archive.clear()
        #expect(try archive.read().isEmpty)
    }

    @Test func rejectsInvalidChanges() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try archive.remember(first, named: "work", replacing: nil)
        let original = try Data(contentsOf: archive.url)
        for name in ["", "work\nopen mail", "../work", "https://example.org"] {
            #expect(throws: WorkflowArchive.Problem.invalid) {
                try archive.remember(second, named: name, replacing: nil)
            }
        }
        #expect(throws: WorkflowArchive.Problem.changed) { try archive.remember(second, named: "work", replacing: nil) }
        #expect(try Data(contentsOf: archive.url) == original)
        for bad in [
            "{", #"{"version":2,"entries":{}}"#, #"{"version":1,"entries":{"work":{"current":{"apps":["terminal"]}}}}"#,
        ] {
            try Data(bad.utf8).write(to: archive.url)
            #expect(throws: (any Error).self) { try archive.remember(first, named: "other", replacing: nil) }
            #expect(try Data(contentsOf: archive.url) == Data(bad.utf8))
        }
    }
}

extension WorkflowArchiveTests {
    private struct Destination: CommandExecutor {
        let isLive = true
        let fail: Bool
        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            if fail { throw StepRefusal("Unavailable") }
            return "opened"
        }
    }

    private func run(_ library: inout WorkflowLibrary, query: String, fail: Bool = false) async throws {
        guard case .run(let replay) = library.handle("/workflow run study " + query, keepHistory: true) else {
            Issue.record("Missing replay")
            return
        }
        let task = AgentRun(
            task: "Run workflow", planner: nil, observer: FixedObserver(),
            executor: Destination(fail: fail), workflow: replay)
        _ = try await task.run { _ in }
    }

    @Test func rememberAfterSuccessOnly() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var library = WorkflowLibrary(folder: folder)
        func message(_ command: String, history: Bool = true) -> String {
            guard case .message(let text) = library.handle("/workflow " + command, keepHistory: history) else {
                Issue.record("Unexpected execution")
                return ""
            }
            return text
        }
        _ = message("teach study open Notes search github")
        _ = message("save study")
        #expect(message("remember study").contains("Run study"))
        try await run(&library, query: "private-query-one")
        #expect(message("remember study", history: false).contains("history"))
        #expect(message("remember study").contains("confirm"))
        _ = message("list")
        #expect(message("confirm study").contains("Review"))
        _ = message("remember study")
        #expect(message("confirm study").contains("Remembered"))
        library = WorkflowLibrary(folder: folder)
        #expect(message("load study").contains("Open Notes"))
        _ = message("remove study")
        _ = message("teach study open Maps search youtube")
        _ = message("save study")
        do {
            try await run(&library, query: "failure", fail: true)
            Issue.record("Failed replay returned normally")
        } catch is StepRefusal {}
        #expect(message("remember study").contains("Run study"))
        #expect(message("kept study").contains("Open Notes"))
        try await run(&library, query: "private-query-two")
        #expect(message("remember study").contains("Replaces"))
        _ = message("confirm study")
        let data = try String(contentsOf: folder.appendingPathComponent("workflows.json"), encoding: .utf8)
        #expect(!data.contains("private-query"))
        #expect(message("restore study").contains("Open Notes"))
        #expect(message("show study").contains("Open Notes"))
        #expect(message("forget study").contains("Forgot"))
        #expect(message("kept").contains("No remembered"))
        #expect(message("show study").contains("No such"))
    }
}

extension WorkflowArchiveTests {
    @Test func revisedSearchAcrossRestarts() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var library = WorkflowLibrary(folder: folder)
        func message(_ command: String) -> String {
            guard case .message(let text) = library.handle("/workflow " + command, keepHistory: true) else {
                Issue.record("Unexpected execution")
                return ""
            }
            return text
        }
        let file = folder.appendingPathComponent("workflows.json")
        _ = message("teach study open Notes search github")
        _ = message("save study")
        try await run(&library, query: "private-original")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        _ = message("remember study")
        _ = message("confirm study")
        let original = try Data(contentsOf: file)
        let revision = "revise study open Notes search youtube"
        for command in [revision, "revise study open Notes search github", revision] {
            _ = message(command)
            _ = message("save study")
            #expect(message("remember study").contains("Run study"))
        }
        try await run(&library, query: "private-success")
        do {
            try await run(&library, query: "private-failure", fail: true)
            Issue.record("Failed replay returned normally")
        } catch is StepRefusal {}
        #expect(message("remember study").contains("Run study"))
        #expect(message("run study").contains("Supply"))
        #expect(try Data(contentsOf: file) == original)
        try await run(&library, query: "private-retry /workflow forget study")
        let review = message("remember study")
        #expect(review.contains("https://github.com/search?q={QUERY}"))
        #expect(review.contains("https://www.youtube.com/results?search_query={QUERY}"))
        #expect(!review.contains("private-"))
        #expect(try Data(contentsOf: file) == original)
        _ = message("confirm study")
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("private-"))
        library = WorkflowLibrary(folder: folder)
        #expect(message("run study fresh").contains("No such"))
        #expect(message("load study").contains("youtube"))
        #expect(message("run study").contains("Supply"))
        #expect(message("restore study").contains("github"))
        #expect(message("remember study").contains("Run study"))
        library = WorkflowLibrary(folder: folder)
        #expect(message("load study").contains("github"))
        #expect(message("forget study").contains("Forgot"))
        #expect(!FileManager.default.fileExists(atPath: file.path))
        library = WorkflowLibrary(folder: folder)
        #expect(message("load study").contains("No such"))
        try WorkflowArchive(url: file).remember(first, named: "study", replacing: nil)
        _ = message("load study")
        try library.clear()
        #expect(message("show study").contains("No such"))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
