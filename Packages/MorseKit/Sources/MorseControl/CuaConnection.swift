import CoreGraphics
import Foundation
import MorseModels
import Synchronization

/// The window handle and snapshot token never cross the planning boundary.
struct CuaWindow: Sendable {
    let pid: Int32
    let title: String
    let frame: CGRect
    let valid: @MainActor @Sendable () -> Bool

    func check() throws {
        try Task.checkCancellation()
        guard DispatchQueue.main.sync(execute: { valid() }) else { throw ControlIssue.changed }
    }
}

/// One child for the visible task. Its synchronous protocol never blocks the
/// UI or the cooperative thread pool. Each call has a fresh, bounded deadline.
actor CuaConnection {
    typealias Wire = CuaDriver.Wire
    typealias Object = Wire.Object
    private nonisolated let queue = DispatchSerialQueue(label: "fyi.savi.morse.cua", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private struct Stop: Sendable {
        var stopped = false
        var interrupt: (@Sendable () -> Void)?
        var pid: Int32?
    }
    private nonisolated let cancellation = Mutex(Stop())
    private let driver: CuaDriver
    private let pictures: Bool
    private var workspace: URL?
    private var wire: Wire?
    private var latest: String?
    private var permissionChecked = false

    init(driver: CuaDriver, pictures: Bool) {
        self.driver = driver
        self.pictures = pictures
    }

    nonisolated func owns(_ source: Int64) -> Bool {
        cancellation.withLock { state in
            guard !state.stopped, source > 0, let pid = state.pid else { return false }
            return source == Int64(pid)
        }
    }

    @discardableResult nonisolated func stop(after previous: Task<Void, Never>? = nil) -> Task<Void, Never>? {
        let needsClose = cancellation.withLock {
            if $0.stopped { return false }
            $0.stopped = true
            $0.interrupt?()
            return true
        }
        guard needsClose else { return nil }
        return Task {
            await close()
            // Close immediately, but let quit await every outstanding cleanup.
            await previous?.value
        }
    }

    private func close() {
        wire?.pipe.close()
        wire = nil
        latest = nil
        permissionChecked = false
        cancellation.withLock {
            $0.interrupt = nil
            $0.pid = nil
        }
        if let workspace { try? FileManager.default.removeItem(at: workspace) }
        workspace = nil
    }

    private func connection() throws -> Wire {
        try Task.checkCancellation()
        if cancellation.withLock({ $0.stopped }) { throw CancellationError() }
        if let wire {
            try wire.pipe.beginRequest(timeout: 4)
            return wire
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        workspace = folder
        let process = try driver.launch(folder, pictures: pictures)
        let new = Wire(pipe: try AgentProcess(helper: process, timeout: 4))
        wire = new
        let cancel = new.pipe.interrupt
        try cancellation.withLock { state in
            if state.stopped { throw CancellationError() }
            state.interrupt = cancel
            state.pid = process.processIdentifier
        }
        try new.initialize()
        return new
    }

    /// A timeout invalidates the channel. In particular, a lost response
    /// after posting input never causes Morse to try another delivery route.
    func run<Value>(_ window: CuaWindow, _ operation: (Wire, Int) throws -> Value) throws -> Value {
        do {
            guard !cancellation.withLock({ $0.stopped }) else { throw CancellationError() }
            try window.check()
            let wire = try connection()
            let list = try wire.call("list_windows", ["pid": window.pid, "on_screen_only": true])
            guard let id = CuaObservation.window(in: list, pid: window.pid, title: window.title, frame: window.frame)
            else { throw ControlIssue.changed }
            try window.check()
            return try operation(wire, id)
        } catch {
            close()
            throw error
        }
    }

    func press(_ target: ControlTarget, numbered: Bool, at window: CuaWindow) throws -> CuaDriver.Outcome {
        latest = nil
        do {
            return try run(window) { wire, id in
                let state = try wire.elements(window.pid, id)
                guard
                    let match = CuaObservation.press(
                        in: state, pid: window.pid, window: id, target: target, numbered: numbered)
                else { return .unsupported }
                try window.check()
                _ = try wire.call(
                    "click",
                    [
                        "pid": window.pid, "window_id": id, "element_token": match.token,
                        "ui_tree_revision": match.revision,
                        "action": "press", "post_action_wait": "none", "delivery_mode": "background",
                    ])
                return .delivered
            }
        } catch ControlIssue.changed {
            return .changed
        }
    }

    func capture(_ window: CuaWindow) throws -> CuaImage {
        guard pictures else { throw ControlIssue.picture }
        latest = nil
        return try run(window) { wire, id in
            if !permissionChecked {
                let flags = try wire.call("check_permissions", ["prompt": false, "probe_direct_capture": false])
                guard flags["screen_recording"] as? Bool == true else { throw ControlIssue.picture }
                permissionChecked = true
            }
            try window.check()
            let image = try wire.image(in: window, id: id)
            try window.check()
            latest = image.capture
            return image
        }
    }

    func perform(_ step: ControlStep, at window: CuaWindow, image: CuaImage? = nil, layout: CGRect? = nil) throws {
        if let image, image.capture != latest { throw ControlIssue.changed }
        latest = nil
        try run(window) { wire, id in
            if let image, image.window != id || image.frame != window.frame { throw ControlIssue.changed }
            try wire.action(step, window: window, id: id, image: image, layout: layout)
        }
    }
}

extension CuaDriver.Wire {
    func elements(_ pid: Int32, _ id: Int) throws -> Object {
        try call(
            "get_window_state",
            [
                "pid": pid, "window_id": id, "tree_format": "elements", "include_screenshot": false,
                "full_output": true, "max_elements": 500, "timeout_ms": 800,
            ])
    }

    func image(in window: CuaWindow, id: Int) throws -> CuaImage {
        let request: Object = [
            "pid": window.pid, "window_id": id, "include_accessibility_tree": false, "include_screenshot": true,
            "screenshot_format": "png", "max_image_dimension": 1568,
        ]
        let result = try self.request("tools/call", ["name": "get_window_state", "arguments": request], image: true)
        guard result["isError"] as? Bool != true, let state = result["structuredContent"] as? Object,
            state["pid"] as? Int == Int(window.pid), state["window_id"] as? Int == id,
            state["screenshot_frame_valid"] as? Bool == true, state["screenshot_mime_type"] as? String == "image/png",
            let width = state["screenshot_width"] as? Int, let height = state["screenshot_height"] as? Int,
            (1...1568).contains(width), (1...1568).contains(height),
            let capture = state["capture_id"] as? String, !capture.isEmpty,
            let content = result["content"] as? [Object],
            let item = content.first(where: { $0["type"] as? String == "image" }),
            let encoded = item["data"] as? String, let png = Data(base64Encoded: encoded),
            png.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])
        else { throw ControlIssue.picture }
        let size = CGSize(width: width, height: height)
        guard
            abs(size.width * window.frame.height - size.height * window.frame.width)
                <= 2 * max(window.frame.width, window.frame.height)
        else { throw ControlIssue.changed }
        return CuaImage(png: png, size: size, frame: window.frame, capture: capture, window: id)
    }
}
