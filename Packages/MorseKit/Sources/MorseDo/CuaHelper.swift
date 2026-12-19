import CryptoKit
import Foundation
import MorseModels
import Security

/// Cua Driver, the helper Morse ships for Background mode (ADR 0087): only the exact pinned
/// upstream build, or the one the release signed with Morse's team and sealed into the app.
public struct CuaHelper: Sendable {
    public let executable: URL
    /// Tests' stand-in driver, a script: started without the checks. Never set in the app.
    let unchecked: Bool

    public init(executable: URL) {
        self.executable = executable
        unchecked = false
    }

    /// A stand-in driver for tests (`CuaWireTests`), started without the checks.
    init(testing executable: URL) {
        self.executable = executable
        unchecked = true
    }

    /// Inside Morse.app.
    public static let bundled = Self(executable: Bundle.main.bundleURL.appending(path: "Contents/Helpers/cua-driver"))
    /// `bundled.verified`, worked out once per launch (it hashes 50–60 MB and checks the
    /// signature): for the check at each key press. Starting the driver checks again.
    public static let bundledVerified = bundled.verified
    static let version = "0.77.0"
    static let pinned = "92877d1789ea74c397faea814e55fa72b9439755e7b77a39cc5a299ac3d76e09"

    public var present: Bool { FileManager.default.isExecutableFile(atPath: executable.path) }

    /// Started in a private, empty folder, without the user's environment.
    func launch(_ workspace: URL) throws -> Process {
        guard verified else { throw StepRefusal("Background mode needs Morse's Cua Driver helper") }
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = workspace
        process.environment = [
            "HOME": workspace.path, "TMPDIR": workspace.path, "CUA_DRIVER_RS_HOME": workspace.path,
            "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "DO_NOT_TRACK": "1",
            "CUA_DRIVER_RS_UPDATE_CHECK": "false",
        ]
        process.arguments = ["mcp", "--direct", "--legacy-mcp", "--cursor-reduced-motion", "on"]
        return process
    }

    public var verified: Bool {
        if unchecked { return present }
        guard present,
            let file = try? executable.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
            file.isRegularFile == true, file.isSymbolicLink == false,
            let size = file.fileSize, (50_000_000...60_000_000).contains(size),
            let binary = try? Data(contentsOf: executable, options: .mappedIfSafe)
        else { return false }
        let digest = SHA256.hash(data: binary).map { String(format: "%02x", $0) }.joined()
        if digest == Self.pinned { return true }
        guard Self.bundled.executable == executable,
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
}

/// The driver's JSON-RPC over stdio, one request at a time.
final class CuaWire {
    typealias Object = [String: Any]
    let pipe: AgentProcess
    private var sequence = 0

    init(pipe: AgentProcess) { self.pipe = pipe }

    func initialize() throws {
        let response = try request(
            "initialize",
            [
                "protocolVersion": "2025-06-18", "capabilities": [:] as Object,
                "clientInfo": ["name": "morse", "version": "1"],
            ])
        guard let server = response["serverInfo"] as? Object, server["name"] as? String == "cua-driver",
            server["version"] as? String == CuaHelper.version
        else { throw StepRefusal("Cua Driver isn't the version Morse checked") }
        try pipe.send(["jsonrpc": "2.0", "method": "notifications/initialized"])
    }

    /// The tool's structured result. A refusal names the driver's reason code only.
    func call(_ name: String, _ arguments: Object, image: Bool = false) throws -> Object {
        let result = try request("tools/call", ["name": name, "arguments": arguments], image: image)
        let data = result["structuredContent"] as? Object ?? [:]
        guard result["isError"] as? Bool != true else { throw CuaRefusal(code: Self.code(data)) }
        return data
    }

    static func code(_ data: Object) -> String {
        for key in ["code", "error_code", "reason"] {
            if let code = data[key] as? String, code.count <= 64, code.allSatisfy({ $0.isLetter || $0 == "_" }) {
                return code
            }
        }
        if let error = data["error"] as? Object { return code(error) }
        return "error"
    }

    private func request(_ method: String, _ params: Object, image: Bool = false) throws -> Object {
        sequence += 1
        try pipe.send(["jsonrpc": "2.0", "method": method, "id": sequence, "params": params])
        for _ in 0..<32 {
            guard
                let message = try JSONSerialization.jsonObject(
                    with: pipe.line(limit: (image ? 14 : 2) * 1024 * 1024)) as? Object
            else { throw CuaFault() }
            if message["id"] == nil { continue }
            guard message["id"] as? Int == sequence, let result = message["result"] as? Object else { throw CuaFault() }
            return result
        }
        throw CuaFault()
    }
}

/// The driver broke its protocol (unreadable, out of turn, no answer): whatever was asked may
/// or may not have happened, so the session can't go on.
struct CuaFault: Error {}

/// The driver refused a call, before posting anything.
struct CuaRefusal: Error, Equatable {
    let code: String
}
