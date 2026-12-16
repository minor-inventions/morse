import CoreGraphics
import Foundation
import MorseModels
import Synchronization

/// Background mode: input goes to the app under each point through Cua Driver, without
/// moving the user's pointer or taking their keyboard focus. The driver clicks in a window's
/// own picture, so Morse finds the window under the point, has the driver read that window
/// once (its picture never leaves the driver), and converts the point into it.
public actor CuaInput: InputDriver {
    private nonisolated let queue = DispatchSerialQueue(label: "fyi.savi.morse.cua-input", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let helper: CuaHelper
    private let windows: any WindowFinder
    private var wire: CuaWire?
    private var workspace: URL?
    /// Windows the driver has read this session, by window ID, with the bounds it read them at.
    private var read: [Int: CuaFrame] = [:]
    private nonisolated let interrupt = Mutex<(@Sendable () -> Void)?>(nil)
    static let session = "morse"
    /// Seconds per input call.
    static let timeout: TimeInterval = 4
    /// Seconds for reading a window: about 0.6 s on the current Space, near 5 s for one on
    /// another Space or display.
    static let readTimeout: TimeInterval = 10

    public init(helper: CuaHelper = .bundled, windows: any WindowFinder = MacWindows()) {
        self.helper = helper
        self.windows = windows
    }

    public nonisolated var name: String { "Background" }
    public nonisolated var reachesBehind: Bool { true }

    public func move(to point: CGPoint) async throws {
        throw StepRefusal("Background mode can't hover: it never moves the pointer")
    }

    /// Reads the front window of the app with `pid` ahead of the first click in it, while the
    /// planner is still writing: the driver's first read of a window is the slow part.
    public func prepare(pid: Int32?) async {
        guard let pid, let window = windows.front(of: pid), read[window.id]?.bounds != window.bounds else { return }
        try? look(at: window)
    }

    public func click(at point: CGPoint, button: MouseButton, count: Int) async throws {
        let (window, at) = try target(point)
        try perform(
            "click", window.arguments(["x": at.x, "y": at.y, "button": button.rawValue, "count": count]), in: window)
    }

    public func drag(from start: CGPoint, to end: CGPoint) async throws {
        let (window, from) = try target(start)
        guard let to = read[window.id]?.pixel(end) else {
            throw StepRefusal("a drag in Background mode stays inside one window")
        }
        try perform(
            "drag",
            window.arguments([
                "from_x": from.x, "from_y": from.y, "to_x": to.x, "to_y": to.y, "duration_ms": 250, "steps": 12,
            ]), in: window)
    }

    public func scroll(at point: CGPoint, dx: Int, dy: Int) async throws {
        let (window, at) = try target(point)
        for (amount, positive, negative) in [(dy, "down", "up"), (dx, "right", "left")] where amount != 0 {
            try perform(
                "scroll",
                window.arguments([
                    "x": at.x, "y": at.y, "direction": amount > 0 ? positive : negative, "by": "line",
                    "amount": min(50, abs(amount)),
                ]), in: window)
        }
    }

    public func type(_ text: String, pid: Int32?) async throws {
        guard let pid else { throw StepRefusal("no app to type into") }
        for piece in DriveInput.pieces(text, longest: 2000) {
            switch piece {
            case .key(let name): try await press(KeyChord([], name), pid: pid)
            case .text(let chunk): try call("type_text", Self.background(["pid": pid, "text": chunk]))
            }
        }
    }

    public func press(_ chord: KeyChord, pid: Int32?) async throws {
        guard let pid else { throw StepRefusal("no app to send keys to") }
        let names = Self.keys(chord)
        if names.count == 1 {
            try call("press_key", Self.background(["pid": pid, "key": names[0]]))
        } else {
            try call("hotkey", Self.background(["pid": pid, "keys": names]))
        }
    }

    public func stop() async {
        interrupt.withLock { $0?() }
        wire?.pipe.close()
        wire = nil
        read = [:]
        if let workspace { try? FileManager.default.removeItem(at: workspace) }
        workspace = nil
    }

    /// The window under `point` and the point in the driver's picture of it, reading the
    /// window first when the driver hasn't yet, or it has moved since.
    private func target(_ point: CGPoint) throws -> (CuaWindowRef, CGPoint) {
        guard let window = windows.window(at: point) else { throw StepRefusal("there's no window at that point") }
        if read[window.id]?.bounds != window.bounds { try look(at: window) }
        guard let at = read[window.id]?.pixel(point) else { throw StepRefusal("that point is outside its window") }
        return (window, at)
    }

    /// Has the driver read `window`, so it can click in it. Only the picture's size comes back
    /// to Morse.
    private func look(at window: CuaWindowRef) throws {
        let state = try call(
            "get_window_state",
            [
                "pid": window.pid, "window_id": window.id, "include_accessibility_tree": false,
                "include_screenshot": true, "screenshot_format": "jpeg", "screenshot_quality": 30,
                "max_image_dimension": 1568, "session": Self.session,
            ], timeout: Self.readTimeout, image: true)
        guard let width = (state["screenshot_width"] as? NSNumber)?.doubleValue,
            let height = (state["screenshot_height"] as? NSNumber)?.doubleValue, width > 0, height > 0
        else { throw StepRefusal("Cua Driver couldn't see that window") }
        read[window.id] = CuaFrame(bounds: window.bounds, pixels: CGSize(width: width, height: height))
    }

    /// One pointer action in `window`. When the driver lost its picture of the window (it
    /// refuses before posting anything), it reads the window again and tries once more.
    private func perform(_ tool: String, _ arguments: CuaWire.Object, in window: CuaWindowRef) throws {
        do {
            try call(tool, arguments)
        } catch let refusal as CuaRefusal where refusal.code == "screenshot_context_missing" {
            try look(at: window)
            try call(tool, arguments)
        }
    }

    @discardableResult
    private func call(
        _ tool: String, _ arguments: CuaWire.Object, timeout: TimeInterval = CuaInput.timeout, image: Bool = false
    ) throws -> CuaWire.Object {
        try Task.checkCancellation()
        do {
            var arguments = arguments
            arguments["session"] = Self.session
            return try connection(timeout: timeout).call(tool, arguments, image: image)
        } catch let refusal as CuaRefusal {
            throw StepRefusal("Cua Driver refused it (\(refusal.code))")
        } catch let refusal as StepRefusal {
            throw refusal
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A lost answer may still have posted the input: the session ends, never resent.
            wire?.pipe.close()
            wire = nil
            read = [:]
            throw StepRefusal("Cua Driver stopped answering")
        }
    }

    private func connection(timeout: TimeInterval) throws -> CuaWire {
        if let wire {
            try wire.pipe.beginRequest(timeout: timeout)
            return wire
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        workspace = folder
        let process = try helper.launch(folder)
        let new = CuaWire(pipe: try AgentProcess(helper: process, timeout: Self.timeout))
        interrupt.withLock { $0 = new.pipe.interrupt }
        wire = new
        try new.initialize()
        try new.pipe.beginRequest(timeout: timeout)
        return new
    }

    static func background(_ arguments: CuaWire.Object) -> CuaWire.Object {
        var arguments = arguments
        arguments["delivery_mode"] = "background"
        arguments["post_action_wait"] = "none"
        return arguments
    }

    /// `cmd+shift+t` as the driver names it: modifiers first.
    static func keys(_ chord: KeyChord) -> [String] {
        let names: [KeyChord.Modifier: String] = [
            .command: "cmd", .control: "ctrl", .option: "option", .shift: "shift", .function: "fn",
        ]
        return chord.modifiers.compactMap { names[$0] } + [chord.key]
    }
}

/// A window the driver can act in.
public struct CuaWindowRef: Sendable, Equatable {
    public var pid: Int32
    /// The window server's number, which the driver calls `window_id`.
    public var id: Int
    /// Global points.
    public var bounds: CGRect

    public init(pid: Int32, id: Int, bounds: CGRect) {
        self.pid = pid
        self.id = id
        self.bounds = bounds
    }

    var target: CuaWire.Object { ["kind": "window", "pid": pid, "window_id": id] }

    func arguments(_ more: CuaWire.Object) -> CuaWire.Object {
        CuaInput.background(more.merging(["pid": pid, "window_id": id]) { $1 })
    }
}

/// How a window's global points map into the driver's picture of it.
struct CuaFrame: Equatable {
    var bounds: CGRect
    /// The picture's size; nil before the driver read it.
    var pixels: CGSize?

    /// `point` in the picture's pixels, or nil outside the window. The far edges are outside.
    func pixel(_ point: CGPoint) -> CGPoint? {
        guard let pixels, bounds.width > 0, bounds.height > 0, point.x >= bounds.minX, point.y >= bounds.minY,
            point.x < bounds.maxX, point.y < bounds.maxY
        else { return nil }
        return CGPoint(
            x: ((point.x - bounds.minX) * pixels.width / bounds.width).rounded(.down),
            y: ((point.y - bounds.minY) * pixels.height / bounds.height).rounded(.down))
    }
}

/// Finds the window under a point, or an app's front window.
public protocol WindowFinder: Sendable {
    func window(at point: CGPoint) -> CuaWindowRef?
    func front(of pid: Int32) -> CuaWindowRef?
}

/// The window server's list, front to back: the first ordinary window (not a menu, the Dock
/// or Morse's own) that contains the point.
public struct MacWindows: WindowFinder {
    public init() {}

    public func window(at point: CGPoint) -> CuaWindowRef? {
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }
        return Self.window(at: point, in: list, ours: getpid())
    }

    public func front(of pid: Int32) -> CuaWindowRef? {
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }
        return Self.windows(in: list, ours: getpid()).first { $0.pid == pid }
    }

    static func window(at point: CGPoint, in list: [[String: Any]], ours: Int32) -> CuaWindowRef? {
        windows(in: list, ours: ours).first { $0.bounds.contains(point) }
    }

    /// Ordinary windows, front to back, never Morse's own.
    static func windows(in list: [[String: Any]], ours: Int32) -> [CuaWindowRef] {
        list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != ours,
                let id = info[kCGWindowNumber as String] as? Int,
                let bounds = info[kCGWindowBounds as String] as? [String: Any],
                let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else { return nil }
            return CuaWindowRef(pid: pid, id: id, bounds: rect)
        }
    }
}
