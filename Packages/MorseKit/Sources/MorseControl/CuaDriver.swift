import CoreGraphics
import CryptoKit
import Foundation
import MorseModels

/// An optional, pinned child, started inside a private temporary directory for a
/// single action. There is no generic "call any tool" surface for a planner.
struct CuaDriver: Sendable {
    let executable: URL
    private static let queue = DispatchQueue(label: "fyi.savi.morse.control.cua", qos: .userInitiated)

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
        try await AgentProcess.run(on: Self.queue, timeout: 4, launch: launch) { pipe, _ in
            let wire = Wire(pipe: pipe)
            try wire.initialize()
            guard DispatchQueue.main.sync(execute: { valid() }) else { return .changed }
            let windows = try wire.call("list_windows", ["pid": pid, "on_screen_only": true])
            guard let id = CuaObservation.window(in: windows, pid: pid, title: windowTitle, frame: frame) else {
                return .unsupported
            }
            guard DispatchQueue.main.sync(execute: { valid() }) else { return .changed }
            let state = try wire.call(
                "get_window_state",
                [
                    "pid": pid, "window_id": id, "tree_format": "elements", "include_screenshot": false,
                    "full_output": true, "max_elements": 500, "timeout_ms": 800,
                ])
            guard let press = CuaObservation.press(in: state, pid: pid, window: id, target: target, numbered: numbered)
            else { return .unsupported }
            guard DispatchQueue.main.sync(execute: { valid() }) else { return .changed }
            // The action is now committed. A timeout or ambiguous result must NEVER
            // dispatch a second press. Morse inspects the native result separately.
            _ = try wire.call(
                "click",
                [
                    "pid": pid, "window_id": id, "element_token": press.token, "ui_tree_revision": press.revision,
                    "action": "press", "post_action_wait": "none", "delivery_mode": "background",
                ])
            return .delivered
        }
    }

    private func launch(_ workspace: URL) throws -> Process {
        // Same binary as the signed upstream release. Never resolve a command from PATH.
        let expected = "686d33f68150143b64b41e360bf0651a38d242540a7f9d51740743600aa34832"
        guard try executable.resourceValues(forKeys: [.fileSizeKey]).fileSize == 55_399_680,
            let binary = try? Data(contentsOf: executable, options: .mappedIfSafe),
            SHA256.hash(data: binary).map({ String(format: "%02x", $0) }).joined() == expected
        else { throw ControlIssue.driver }
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = workspace
        process.environment = [
            "HOME": workspace.path, "TMPDIR": workspace.path, "CUA_DRIVER_RS_HOME": workspace.path,
            "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "DO_NOT_TRACK": "1",
            "CUA_DRIVER_RS_UPDATE_CHECK": "false",
        ]
        process.arguments = ["mcp", "--direct", "--text-only", "--cursor-reduced-motion", "on"]
        return process
    }

    private final class Wire {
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

        func request(_ method: String, _ params: Object) throws -> Object {
            sequence += 1
            try pipe.send(["jsonrpc": "2.0", "method": method, "id": sequence, "params": params])
            for _ in 0..<32 {
                guard let message = try JSONSerialization.jsonObject(with: pipe.line()) as? Object else {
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
