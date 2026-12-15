import CoreGraphics
import CryptoKit
import Foundation
import MorseModels
import Security

/// Only the exact, verified binary may be used. The driver never exposes a
/// general tool name or a script prompt to a planner.
struct CuaDriver: Sendable {
    let executable: URL

    static var bundled: Self? {
        let file = Bundle.main.bundleURL.appending(path: "Contents/Helpers/cua-driver")
        return FileManager.default.isExecutableFile(atPath: file.path) ? Self(executable: file) : nil
    }

    enum Outcome: Sendable {
        /// A complete preflight found no compatible route. No input was attempted.
        case unsupported
        case changed
        case delivered
    }

    func press(
        pid: Int32, windowTitle: String, frame: CGRect, target: ControlTarget, numbered: Bool = false,
        valid: @escaping @MainActor @Sendable () -> Bool
    ) async throws -> Outcome {
        let channel = CuaConnection(driver: self, pictures: false)
        defer { channel.stop() }
        let window = CuaWindow(pid: pid, title: windowTitle, frame: frame, valid: valid)
        return try await channel.press(target, numbered: numbered, at: window)
    }

    func launch(_ workspace: URL, pictures: Bool) throws -> Process {
        guard verified else { throw ControlIssue.driver }
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = workspace
        process.environment = [
            "HOME": workspace.path, "TMPDIR": workspace.path, "CUA_DRIVER_RS_HOME": workspace.path,
            "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "DO_NOT_TRACK": "1",
            "CUA_DRIVER_RS_UPDATE_CHECK": "false",
        ]
        process.arguments = ["mcp", "--direct", "--cursor-reduced-motion", "on"]
        if !pictures { process.arguments?.append("--text-only") }
        return process
    }

    /// Unsigned local builds may use only the exact upstream binary. The
    /// distribution build signs the same helper after verifying that pin.
    /// Its new digest is sealed into the signed app's Info.plist.
    var verified: Bool {
        guard
            let file = try? executable.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
            file.isRegularFile == true, file.isSymbolicLink == false,
            let size = file.fileSize, (50_000_000...60_000_000).contains(size),
            let binary = try? Data(contentsOf: executable, options: .mappedIfSafe)
        else { return false }
        let digest = SHA256.hash(data: binary).map { String(format: "%02x", $0) }.joined()
        if digest == "686d33f68150143b64b41e360bf0651a38d242540a7f9d51740743600aa34832" { return true }
        guard Self.bundled?.executable == executable,
            let sealed = Bundle.main.object(forInfoDictionaryKey: "MorseCuaDriverSHA256") as? String,
            sealed == digest
        else { return false }
        let rule = """
            anchor apple generic and certificate leaf[subject.OU] = "7V37E9XS66"
            and identifier "fyi.savi.morse.cua-driver"
            """
        var requirement: SecRequirement?
        var code: SecStaticCode?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
            let requirement,
            SecStaticCodeCreateWithPath(executable as CFURL, [], &code) == errSecSuccess, let code
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures).union(.noNetworkAccess)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    final class Wire {
        typealias Object = [String: Any]
        let pipe: AgentProcess
        var sequence = 0

        init(pipe: AgentProcess) { self.pipe = pipe }

        func initialize() throws {
            let response = try request(
                "initialize",
                [
                    "protocolVersion": "2025-06-18", "capabilities": [:] as Object,
                    "clientInfo": ["name": "morse", "version": "1"],
                ])
            guard let server = response["serverInfo"] as? Object,
                server["name"] as? String == "cua-driver", server["version"] as? String == "0.76.1"
            else { throw ControlIssue.driver }
            try pipe.send(["jsonrpc": "2.0", "method": "notifications/initialized"])
        }

        func call(_ name: String, _ args: Object) throws -> Object {
            let result = try request("tools/call", ["name": name, "arguments": args])
            guard result["isError"] as? Bool != true, let data = result["structuredContent"] as? Object
            else { throw ControlIssue.driver }
            return data
        }

        func request(_ method: String, _ params: Object, image: Bool = false) throws -> Object {
            sequence += 1
            try pipe.send(["jsonrpc": "2.0", "method": method, "id": sequence, "params": params])
            for _ in 0..<32 {
                guard
                    let message = try JSONSerialization.jsonObject(
                        with: pipe.line(limit: (image ? 14 : 2) * 1024 * 1024)) as? Object
                else {
                    throw ControlIssue.driver
                }
                if message["id"] == nil { continue }
                guard message["id"] as? Int == sequence, let result = message["result"] as? Object else {
                    throw ControlIssue.driver
                }
                return result
            }
            throw ControlIssue.driver
        }
    }
}
