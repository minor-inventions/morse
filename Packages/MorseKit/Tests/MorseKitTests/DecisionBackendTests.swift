import Foundation
import Testing

private final class DecisionRunnerMarker {}

struct DecisionBackendTests {
    let folder = TestFolder()

    func status(_ args: [String]) throws -> Int32 {
        let fixture = try folder.write("set.json", #"{"cases":[]}"#)
        let runner = Process()
        runner.executableURL = Bundle(for: DecisionRunnerMarker.self).bundleURL
            .deletingLastPathComponent().appending(path: "morse-decide")
        runner.arguments = ["--set", fixture.path] + args
        // Never inherit provider keys, even if parsing regresses to the default backends.
        runner.environment = [:]
        runner.standardOutput = FileHandle.nullDevice
        runner.standardError = FileHandle.nullDevice
        try runner.run()
        runner.waitUntilExit()
        return runner.terminationStatus
    }

    @Test(
        "An explicit backend selection cannot fall back to defaults or silently run nothing",
        arguments: [
            ["--backend"], ["--backend", ""], ["--backend", ",,"], ["--backend", "rules,"],
            ["--backend", "rules", "--backend"], ["--backend", "--all"], ["--backend", "unknown"],
            ["--backend", "openai"], ["--backend", "combined"], ["--backend", "openrouter"],
        ])
    func invalidSelection(_ args: [String]) throws {
        #expect(try status(args) == 2)
    }

    @Test("Omission and explicit rules both work offline")
    func offline() throws {
        #expect(try status([]) == 0)
        #expect(try status(["--backend", "rules"]) == 0)
    }
}
