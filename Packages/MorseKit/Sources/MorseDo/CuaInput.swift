import AppKit
import Foundation
import MorseContext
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
    /// Read from outside the actor, which a call in flight holds. One lock, so a driver
    /// started while `stop` runs is either cut short by it or never used.
    private nonisolated let lifetime = Mutex(Lifetime())
    struct Lifetime {
        /// Once stopped, never started again: a late `prepare` can't relaunch the driver.
        var stopped = false
        /// Cuts short a call in flight.
        var interrupt: (@Sendable () -> Void)?
    }
    static let session = "morse"
    /// Seconds per input call.
    static let timeout: TimeInterval = 4
    /// Seconds for reading a window: about 0.6 s on the current Space, near 5 s for one on
    /// another Space or display.
    static let readTimeout: TimeInterval = 10

    /// Seconds for the driver to start and answer `initialize`; each call then has its own.
    private let startTimeout: TimeInterval

    public init(helper: CuaHelper = .bundled, windows: any WindowFinder = MacWindows()) {
        self.helper = helper
        self.windows = windows
        startTimeout = Self.timeout
    }

    /// A test's stand-in driver is a Python script, which can take longer than the bundled
    /// driver to start on a busy runner.
    init(helper: CuaHelper, startTimeout: TimeInterval, windows: any WindowFinder = MacWindows()) {
        self.helper = helper
        self.windows = windows
        self.startTimeout = startTimeout
    }

    public nonisolated var reachesBehind: Bool { true }

    public func move(to point: CGPoint) async throws {
        throw StepRefusal("Background mode can't hover: it never moves the pointer")
    }

    /// Reads the front window of the app with `pid` ahead of the first click in it, while the
    /// planner is still writing: the driver's first read of a window is the slow part.
    public func prepare(pid: Int32?) async {
        guard let pid, let window = windows.front(of: pid), !window.isPrivate,
            read[window.id]?.bounds != window.bounds
        else { return }
        try? look(at: window)
    }

    public func click(at point: CGPoint, button: MouseButton, count: Int) async throws {
        try perform("click", at: point) { window, frame in
            let at = try Self.pixel(point, in: frame)
            return window.arguments(["x": at.x, "y": at.y, "button": button.rawValue, "count": count])
        }
    }

    public func drag(from start: CGPoint, to end: CGPoint) async throws {
        try perform("drag", at: start) { window, frame in
            let from = try Self.pixel(start, in: frame)
            guard let to = frame.pixel(end) else {
                throw StepRefusal("a drag in Background mode stays inside one window")
            }
            return window.arguments([
                "from_x": from.x, "from_y": from.y, "to_x": to.x, "to_y": to.y, "duration_ms": 250, "steps": 12,
            ])
        }
    }

    public func scroll(at point: CGPoint, dx: Int, dy: Int) async throws {
        var landed = false
        for (amount, positive, negative) in [(dy, "down", "up"), (dx, "right", "left")] where amount != 0 {
            try send(after: landed) {
                try perform("scroll", at: point, underWay: landed) { window, frame in
                    let at = try Self.pixel(point, in: frame)
                    return window.arguments([
                        "x": at.x, "y": at.y, "direction": amount > 0 ? positive : negative, "by": "line",
                        "amount": min(50, abs(amount)),
                    ])
                }
            }
            landed = true
        }
    }

    public func type(_ text: String, pid: Int32?) async throws {
        guard let pid else { throw StepRefusal("no app to type into") }
        var landed = false
        for piece in DriveInput.pieces(text, longest: 2000) {
            try send(after: landed) {
                switch piece {
                case .key(let name): try press(KeyChord([], name), pid: pid, underWay: landed)
                case .text(let chunk):
                    try call(
                        "type_text", Self.background(["pid": pid, "text": chunk]), posts: true, underWay: landed)
                }
            }
            landed = true
        }
    }

    /// One piece of a step sent in several. Once one `landed` (maybe a return that sent), a
    /// refusal says so, so the step is never done again whole.
    private func send(after landed: Bool, _ piece: () throws -> Void) throws {
        do {
            try piece()
        } catch let refusal as StepRefusal where landed && !refusal.inputPosted {
            throw StepRefusal("\(Self.partly) (\(refusal.reason)): look before doing it again", inputPosted: true)
        }
    }

    public func press(_ chord: KeyChord, pid: Int32?) async throws {
        guard let pid else { throw StepRefusal("no app to send keys to") }
        try press(chord, pid: pid, underWay: false)
    }

    private func press(_ chord: KeyChord, pid: Int32, underWay: Bool) throws {
        let names = chord.parts
        if names.count == 1 {
            try call("press_key", Self.background(["pid": pid, "key": names[0]]), posts: true, underWay: underWay)
        } else {
            try call("hotkey", Self.background(["pid": pid, "keys": names]), posts: true, underWay: underWay)
        }
    }

    /// Ends the session for good: cuts short a call in flight (which holds the actor), then
    /// closes the driver and removes its folder.
    public nonisolated func stop() async {
        let interrupt = lifetime.withLock {
            $0.stopped = true
            return $0.interrupt
        }
        interrupt?()
        await close()
    }

    private func close() {
        wire?.pipe.close()
        wire = nil
        read = [:]
        if let workspace { try? FileManager.default.removeItem(at: workspace) }
        workspace = nil
    }

    static func pixel(_ point: CGPoint, in frame: CuaFrame) throws -> CGPoint {
        guard let at = frame.pixel(point) else { throw StepRefusal("that point is outside its window") }
        return at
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

    /// One pointer action in the window under `point`, with `arguments` in the driver's picture
    /// of it, read first when the driver hasn't yet or the window moved since. When the driver
    /// lost that picture (it refuses before posting anything), it reads the window again and
    /// tries once more, with the arguments worked out from the new picture.
    private func perform(
        _ tool: String, at point: CGPoint, underWay: Bool = false,
        _ arguments: (CuaWindowRef, CuaFrame) throws -> CuaWire.Object
    ) throws {
        guard let window = windows.window(at: point), !window.isPrivate else {
            throw StepRefusal("there's no window Morse may act on at that point")
        }
        if read[window.id]?.bounds != window.bounds { try look(at: window) }
        do {
            try call(tool, try arguments(window, try frame(window)), posts: true, retrying: true, underWay: underWay)
        } catch let refusal as CuaRefusal where refusal.code == Self.lostPicture {
            read[window.id] = nil
            try look(at: window)
            try call(tool, try arguments(window, try frame(window)), posts: true, underWay: underWay)
        }
    }

    private func frame(_ window: CuaWindowRef) throws -> CuaFrame {
        guard let frame = read[window.id] else { throw StepRefusal("Cua Driver couldn't see that window") }
        return frame
    }

    static let lostPicture = "screenshot_context_missing"
    static let partly = "Cua Driver did only part of it"

    /// One call. A refusal (nothing posted) is a `StepRefusal`, but for a lost picture when
    /// `retrying`, which `perform` handles. Any other failure ends the session; after input
    /// (`posts`) it ends the run too, since the input may have landed and must not be sent again.
    ///
    /// Starting the driver or reading a window can take seconds, so input is refused here if the
    /// user changed the request meanwhile, unless the step is already `underWay`.
    @discardableResult
    private func call(
        _ tool: String, _ arguments: CuaWire.Object, timeout: TimeInterval = CuaInput.timeout, image: Bool = false,
        posts: Bool = false, retrying: Bool = false, underWay: Bool = false
    ) throws -> CuaWire.Object {
        try Task.checkCancellation()
        do {
            var arguments = arguments
            arguments["session"] = Self.session
            let wire = try connection(timeout: timeout)
            if posts, !underWay { try GatedExecutor.stillWanted() }
            return try wire.call(tool, arguments, image: image)
        } catch let refusal as CuaRefusal {
            if retrying, refusal.code == Self.lostPicture { throw refusal }
            // "type_text_incomplete": some of it was typed. The next look shows how much.
            if refusal.code.hasSuffix("_incomplete") {
                throw StepRefusal("\(Self.partly) (\(refusal.code)): look before doing it again", inputPosted: true)
            }
            throw StepRefusal("Cua Driver refused it (\(refusal.code))")
        } catch let refusal as StepRefusal {
            throw refusal
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            close()
            if lifetime.withLock({ $0.stopped }) { throw CancellationError() }
            if posts { throw AgentError.inputUnconfirmed }
            throw StepRefusal("Cua Driver stopped answering")
        }
    }

    /// The live session, started on first use: kept only once the driver proved its version.
    private func connection(timeout: TimeInterval) throws -> CuaWire {
        if let wire {
            try wire.pipe.beginRequest(timeout: timeout)
            return wire
        }
        guard !lifetime.withLock({ $0.stopped }) else { throw CancellationError() }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        workspace = folder
        var new: CuaWire?
        do {
            let process = try helper.launch(folder)
            let started = CuaWire(pipe: try AgentProcess(helper: process, timeout: startTimeout))
            new = started
            let live = lifetime.withLock {
                if !$0.stopped { $0.interrupt = started.pipe.interrupt }
                return !$0.stopped
            }
            guard live else { throw CancellationError() }
            try started.initialize()
            try started.pipe.beginRequest(timeout: timeout)
            wire = started
            return started
        } catch {
            new?.pipe.close()
            close()
            if error is CancellationError || lifetime.withLock({ $0.stopped }) { throw CancellationError() }
            if let refusal = error as? StepRefusal { throw refusal }
            throw StepRefusal("Cua Driver didn't start")
        }
    }

    static func background(_ arguments: CuaWire.Object) -> CuaWire.Object {
        var arguments = arguments
        arguments["delivery_mode"] = "background"
        arguments["post_action_wait"] = "none"
        return arguments
    }

}

/// A window the driver can act in.
public struct CuaWindowRef: Sendable, Equatable {
    public var pid: Int32
    /// The window server's number, which the driver calls `window_id`.
    public var id: Int
    /// Global points.
    public var bounds: CGRect
    /// A password manager's or Morse's: never read, captured or acted on.
    public var isPrivate: Bool

    public init(pid: Int32, id: Int, bounds: CGRect, isPrivate: Bool = false) {
        self.pid = pid
        self.id = id
        self.bounds = bounds
        self.isPrivate = isPrivate
    }

    func arguments(_ more: CuaWire.Object) -> CuaWire.Object {
        CuaInput.background(more.merging(["pid": pid, "window_id": id]) { $1 })
    }
}

/// How a window's global points map into the driver's picture of it.
struct CuaFrame: Equatable {
    var bounds: CGRect
    var pixels: CGSize

    /// `point` in the picture's pixels, or nil outside the window. The far edges are outside.
    func pixel(_ point: CGPoint) -> CGPoint? {
        guard bounds.width > 0, bounds.height > 0, point.x >= bounds.minX, point.y >= bounds.minY,
            point.x < bounds.maxX, point.y < bounds.maxY
        else { return nil }
        return CGPoint(
            x: ((point.x - bounds.minX) * pixels.width / bounds.width).rounded(.down),
            y: ((point.y - bounds.minY) * pixels.height / bounds.height).rounded(.down))
    }
}

/// Finds the window under a point, or an app's front window.
public protocol WindowFinder: Sendable {
    /// The ordinary window under `point`, what Background mode acts in.
    func window(at point: CGPoint) -> CuaWindowRef?
    /// Whatever is on top at `point` at any level (a menu, the Dock, a panel), where real
    /// input lands.
    func topmost(at point: CGPoint) -> CuaWindowRef?
    func front(of pid: Int32) -> CuaWindowRef?
}

/// The window server's list, front to back: the first ordinary window (not a menu, the Dock
/// or this process's own) that contains the point. A password manager's or Morse's window
/// stays in the list, marked private, so nothing reaches the window behind it instead. On top
/// (`topmost`, where Drive's real clicks land) this process's own windows count too, as
/// private, all but those kept out of captures (the pill while Drive mode works, which
/// passes clicks through).
public struct MacWindows: WindowFinder {
    public init() {}

    public func window(at point: CGPoint) -> CuaWindowRef? {
        Self.window(at: point, in: Self.list, ours: getpid(), isPrivate: Self.isPrivate)
    }

    public func topmost(at point: CGPoint) -> CuaWindowRef? {
        Self.windows(in: Self.list, ours: getpid(), isPrivate: Self.isPrivate, anyLayer: true).first {
            $0.bounds.contains(point)
        }
    }

    var ordinary: [CuaWindowRef] {
        Self.windows(in: Self.list, ours: getpid(), isPrivate: Self.isPrivate)
    }

    public func front(of pid: Int32) -> CuaWindowRef? {
        ordinary.first { $0.pid == pid }
    }

    package func contains(_ target: CuaWindowRef) -> Bool {
        guard let id = CGWindowID(exactly: target.id),
            let entries = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
            entries.first?[kCGWindowIsOnscreen as String] as? Bool == true
        else { return false }
        return Self.windows(in: entries, ours: getpid(), isPrivate: Self.isPrivate).contains(target)
    }

    private static var list: [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
    }

    static func isPrivate(_ pid: Int32) -> Bool {
        guard let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
        return ScreenPrivacy.passwordManagers.contains(id) || ScreenPrivacy.isMorse(id)
    }

    static func window(
        at point: CGPoint, in list: [[String: Any]], ours: Int32, isPrivate: (Int32) -> Bool = { _ in false }
    ) -> CuaWindowRef? {
        windows(in: list, ours: ours, isPrivate: isPrivate).first { $0.bounds.contains(point) }
    }

    /// Ordinary windows (or with `anyLayer`, every window), front to back, never a clear or
    /// empty one. This process's own are left out of ordinary ones (Background mode reaches
    /// the app behind them, as the picture shows it); with `anyLayer` they're private, but
    /// for those kept out of captures, which take no clicks.
    static func windows(
        in list: [[String: Any]], ours: Int32, isPrivate: (Int32) -> Bool = { _ in false }, anyLayer: Bool = false
    ) -> [CuaWindowRef] {
        list.compactMap { info in
            guard anyLayer || info[kCGWindowLayer as String] as? Int == 0,
                let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                pid != ours || anyLayer && info[kCGWindowSharingState as String] as? Int != 0,
                let id = info[kCGWindowNumber as String] as? Int,
                let bounds = info[kCGWindowBounds as String] as? [String: Any],
                let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                // A clear or empty window (a browser's helper) gets no clicks: it isn't one.
                rect.width > 1, rect.height > 1, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0
            else { return nil }
            return CuaWindowRef(pid: pid, id: id, bounds: rect, isPrivate: pid == ours || isPrivate(pid))
        }
    }
}
