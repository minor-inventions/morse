import Foundation
import Testing

@testable import MorseModels

extension ClaudeFixture {
    @discardableResult func install(in scratch: TestFolder, at path: String = ".local/bin/claude") throws -> URL {
        let url = scratch.url.appending(path: path)
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createSymbolicLink(at: url, withDestinationURL: client.executable)
        return url
    }

    var launched: Bool {
        ["statusChecks", "workspace"].contains { FileManager.default.fileExists(atPath: root.appending(path: $0).path) }
    }
}

@Suite struct ClaudeCLIInstallationTests {
    private let scratch = TestFolder()

    @Test("Discovery ignores PATH, non-executables and another host’s managed provider")
    func unavailable() throws {
        let fake = try ClaudeFixture(scratch)
        let home = scratch.url
        try scratch.write(".local/bin/claude")
        #expect(ClaudeCLI.installed(home: home, systemRoot: home, environment: ["PATH": fake.root.path]) == nil)
        try fake.install(in: scratch, at: "usr/local/bin/claude")
        let managed = ["CLAUDE_CODE_PROVIDER_MANAGED_BY_HOST": "1"]
        #expect(ClaudeCLI.installed(home: home, systemRoot: home, environment: managed) == nil)
        #expect(!fake.launched)
    }

    @Test(
        "Only loading models launches the known installation",
        arguments: [
            ".local/bin/claude", "opt/homebrew/bin/claude", "usr/local/bin/claude",
            ".local/share/mise/installs/claude/latest/claude",
        ])
    func discover(_ path: String) async throws {
        let fake = try ClaudeFixture(scratch)
        let url = try fake.install(in: scratch, at: path)
        let cli = try #require(ClaudeCLI.installed(home: scratch.url, systemRoot: scratch.url, environment: [:]))
        #expect(cli.installationURL == url)
        #expect(!fake.launched)
        #expect(try await cli.models().map(\.id) == ["claude-test"])
        #expect(fake.launched)
        #expect(try fake.userFrames().isEmpty)
    }

    @Test("A retargeted symlink stops the task without launching another installation or sending any frame")
    func retarget() async throws {
        let first = try ClaudeFixture(scratch)
        let other = try ClaudeFixture(scratch)
        let link = try first.install(in: scratch)
        try other.install(in: scratch, at: "opt/homebrew/bin/claude")
        let cli = try #require(ClaudeCLI.installed(home: scratch.url, systemRoot: scratch.url, environment: [:]))
        _ = try await cli.models()
        #expect(first.launched)
        try FileManager.default.removeItem(at: link)
        try other.install(in: scratch)
        await #expect(throws: CLIError.installationChanged) {
            try await cli.plan(ClaudeCLITests.turn, model: "claude-test") { _ in Issue.record("Unexpected reply") }
        }
        #expect(try first.userFrames().isEmpty)
        #expect(!other.launched)
    }
}
