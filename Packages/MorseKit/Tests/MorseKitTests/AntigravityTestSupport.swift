import Foundation
import Testing

@testable import MorseModels

/// A local executable in place of Google's CLI. Exercises real pipes, framing and
/// cancellation without calling Google or touching anyone's Antigravity profile.
struct FakeAntigravity {
    // macOS checks each new executable on first use. Share the launcher so
    // parallel tests don't queue up for that check and miss their deadlines.
    private static let launcher = morseRepository.appendingPathComponent("Packages/MorseKit/Tests/Fixtures/agy")

    let root: URL
    let client: Antigravity
    /// The same launch the client uses, for tests that drive `AgentProcess.run` themselves.
    let installation: AntigravityInstallation

    init(_ scratch: TestFolder, _ replies: String, timeout: TimeInterval = 5) throws {
        let script = """
            #!/bin/sh
            set -eu
            capture="$(dirname "$0")/input"
            receive() { IFS= read -r line; printf '%s\\n' "$line" >> "$capture"; }
            receive
            echo '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1,"agentInfo":{"name":"Antigravity ACP Server","version":"1.5.30"},"authMethods":[{"id":"oauth-personal"}],"agentCapabilities":{"auth":{"logout":{}}}}}'
            \(replies)
            """
        root = try scratch.write("\(UUID())/fake agy", script).deletingLastPathComponent()
        let profile = root.appending(path: "profile")
        installation = AntigravityInstallation(executable: Self.launcher, profile: profile, timeout: timeout)
        client = Antigravity(executable: Self.launcher, profile: profile, timeout: timeout)
    }

    func requests() throws -> [[String: Any]] {
        try String(contentsOf: root.appending(path: "input"), encoding: .utf8).split(separator: "\n").map { line in
            try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        }
    }
}
