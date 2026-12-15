import Foundation
import Testing

@testable import MorseModels

/// A local executable in place of Google's CLI. Exercises real pipes, framing and
/// cancellation without calling Google or touching anyone's Antigravity profile.
struct FakeAntigravity {
    /// One executable for the whole run. macOS checks each newly written program the first time
    /// it runs (about 0.3 s here, one at a time), so a new executable per test made parallel
    /// tests queue behind each other and miss their deadlines. This one hands each test's script
    /// to the system shell, which macOS has already checked.
    private static let launcher: URL = {
        let folder = FileManager.default.temporaryDirectory.appending(path: "morse-fake-agy-\(UUID().uuidString)")
        let url = folder.appending(path: "agy")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data("#!/bin/sh\nexec /bin/sh \"$(dirname \"$HOME\")/fake agy\" \"$@\"\n".utf8).write(to: url)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }()

    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let client: Antigravity
    /// The same launch the client uses, for tests that drive `AgentProcess.run` themselves.
    let installation: AntigravityInstallation

    init(_ replies: String, timeout: TimeInterval = 5) throws {
        let executable = root.appending(path: "fake agy")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let script = """
            #!/bin/sh
            set -eu
            capture="$(dirname "$0")/input"
            receive() { IFS= read -r line; printf '%s\\n' "$line" >> "$capture"; }
            receive
            echo '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1,"agentInfo":{"name":"Antigravity ACP Server","version":"1.5.30"},"authMethods":[{"id":"oauth-personal"}],"agentCapabilities":{"auth":{"logout":{}}}}}'
            \(replies)
            """
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        installation = AntigravityInstallation(
            executable: Self.launcher, profile: root.appending(path: "profile"), timeout: timeout)
        client = Antigravity(executable: Self.launcher, profile: root.appending(path: "profile"), timeout: timeout)
    }

    func requests() throws -> [[String: Any]] {
        try String(contentsOf: root.appending(path: "input"), encoding: .utf8).split(separator: "\n").map { line in
            try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        }
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}
