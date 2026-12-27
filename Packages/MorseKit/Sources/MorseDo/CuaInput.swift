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
    private let calls: Calls

    /// What Morse does itself, where the driver can't. A test stands in for it.
    struct Calls: Sendable {
        /// Puts the text cursor where a click would, in a native text field.
        var caret: @Sendable (CGPoint, Int32) throws -> ScreenReader.Caret = {
            try ScreenReader.putCaret(at: $0, pid: $1) { try GatedExecutor.stillWanted() }
        }
        var front: @Sendable () async -> Int32? = {
            await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        }
        /// Keys to one app's process, for the app in front.
        var keys: any InputDriver = DriveInput()
        /// Where keys to an app go now.
        var focus: @Sendable (Int32) -> ScreenReader.Focus? = { ScreenReader.focusNow(pid: $0) }
        var prompted: @Sendable () -> Bool = { SystemPrompt.isShowing() }
    }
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
    /// Seconds per input call. The first key sent to a browser showing an empty page takes the driver about 5:
    /// it waits for the page to have something in it.
    static let timeout: TimeInterval = 10
    /// Seconds for reading a window: about 0.6 s on the current Space, near 5 s for one on
    /// another Space or display.
    static let readTimeout: TimeInterval = 10

    /// Seconds for the driver to start and answer `initialize`; each call then has its own.
    private let startTimeout: TimeInterval

    public init(helper: CuaHelper = .bundled, windows: any WindowFinder = MacWindows()) {
        self.helper = helper
        self.windows = windows
        calls = Calls()
        startTimeout = Self.timeout
    }

    /// A test's stand-in driver is a Python script, which can take longer than the bundled
    /// driver to start on a busy runner.
    init(
        helper: CuaHelper, startTimeout: TimeInterval, windows: any WindowFinder = MacWindows(), calls: Calls = Calls()
    ) {
        self.helper = helper
        self.windows = windows
        self.calls = calls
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
        // The driver's click in native text always leaves the cursor at its start, up to a second late: what
        // was typed or selected meanwhile goes to the wrong place.
        if button == .left, count == 1, let window = windows.window(at: point), !window.isPrivate {
            try GatedExecutor.stillWanted()
            switch try calls.caret(point, window.pid) {
            case .placed: return
            case .notText: break
            case .unsure:
                throw StepRefusal(
                    "that field may have focus, but its cursor may be elsewhere: look before typing",
                    inputPosted: true, selectionOnly: true)
            }
        }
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
            try await send(after: landed) {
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
            try await send(after: landed) {
                switch piece {
                case .key(let name): try await press(KeyChord([], name), pid: pid, underWay: landed)
                case .text(let chunk):
                    // Without the driver it goes a few characters at a time, and the focus can move between them.
                    let few = DriveInput.pieces(chunk).compactMap { if case .text(let few) = $0 { few } else { nil } }
                    try await keys(
                        "type_text", ["text": chunk], pid: pid, underWay: landed,
                        direct: few.map { few in { try await $0.type(few, pid: pid) } })
                }
            }
            landed = true
        }
    }

    /// One piece of a step sent in several. Once one `landed` (maybe a return that sent), a
    /// refusal says so, so the step is never done again whole.
    private func send(after landed: Bool, _ piece: () async throws -> Void) async throws {
        do {
            try await piece()
        } catch let refusal as StepRefusal where landed && !refusal.inputPosted {
            throw StepRefusal("\(Self.partly) (\(refusal.reason)): look before doing it again", inputPosted: true)
        }
    }

    public func press(_ chord: KeyChord, pid: Int32?) async throws {
        guard let pid else { throw StepRefusal("no app to send keys to") }
        try await press(chord, pid: pid, underWay: false)
    }

    private func press(_ chord: KeyChord, pid: Int32, underWay: Bool) async throws {
        let names = chord.parts
        let (tool, named): (String, CuaWire.Object) =
            names.count == 1 ? ("press_key", ["key": names[0]]) : ("hotkey", ["keys": names])
        try await keys(tool, named, pid: pid, underWay: underWay, direct: [{ try await $0.press(chord, pid: pid) }])
    }

    /// Keys for the app with `pid`. When it has several windows and the driver can't tell which takes them, it
    /// refuses before sending any. In the app in front macOS knows, so they go to its process as they are (`direct`),
    /// as in a name being typed in Finder; behind other apps they go to its front window. Either way only while
    /// what had focus before the first try, which was checked, still does.
    private func keys(
        _ tool: String, _ arguments: CuaWire.Object, pid: Int32, underWay: Bool,
        direct: [@Sendable (any InputDriver) async throws -> Void]
    ) async throws {
        var arguments = arguments
        arguments["pid"] = pid
        let (focus, window) = (calls.focus(pid), windows.front(of: pid))
        do {
            try call(tool, Self.background(arguments), posts: true, retrying: Self.unsureWindow, underWay: underWay)
        } catch let refusal as CuaRefusal {
            let inFront = await calls.front() == pid
            func check() throws {
                guard let focus, !focus.secure, calls.focus(pid) == focus, let window, !window.isPrivate,
                    windows.front(of: pid) == window, !calls.prompted()
                else { throw StepRefusal("Cua Driver refused it (\(refusal.code)): look again") }
            }
            try check()
            if !underWay { try GatedExecutor.stillWanted() }
            if inFront {
                for (index, piece) in direct.enumerated() {
                    try await send(after: index > 0) {
                        if index > 0 {
                            guard await calls.front() == pid else { throw StepRefusal("another app came in front") }
                            try check()
                        }
                        try await piece(calls.keys)
                    }
                }
                return
            }
            // The focus can be in a panel over the document, and the keys would go to the document.
            guard let window, focus?.window.map({ AccessibilityControls.same($0, window.bounds) }) == true else {
                throw StepRefusal("Cua Driver refused it (\(refusal.code)): look again")
            }
            arguments["window_id"] = window.id
            try call(tool, Self.background(arguments), posts: true, underWay: underWay)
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
            try call(
                tool, try arguments(window, try frame(window)), posts: true, retrying: Self.lostPicture,
                underWay: underWay)
        } catch is CuaRefusal {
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
    static let unsureWindow = "ambiguous_window_target"
    static let pageMenu = "select_menu_would_raise_window"
    static let partly = "Cua Driver did only part of it"

    /// One call. A refusal (nothing posted) is a `StepRefusal`, but for the one named by
    /// `retrying`, which the caller handles. Any other failure ends the session; after input
    /// (`posts`) it ends the run too, since the input may have landed and must not be sent again.
    ///
    /// Starting the driver or reading a window can take seconds, so input is refused here if the
    /// user changed the request meanwhile, unless the step is already `underWay`.
    @discardableResult
    private func call(
        _ tool: String, _ arguments: CuaWire.Object, timeout: TimeInterval = CuaInput.timeout, image: Bool = false,
        posts: Bool = false, retrying: String? = nil, underWay: Bool = false
    ) throws -> CuaWire.Object {
        try Task.checkCancellation()
        do {
            var arguments = arguments
            arguments["session"] = Self.session
            let wire = try connection(timeout: timeout)
            if posts, !underWay { try GatedExecutor.stillWanted() }
            return try wire.call(tool, arguments, image: image)
        } catch let refusal as CuaRefusal {
            if refusal.code == retrying { throw refusal }
            // "type_text_incomplete": some of it was typed. The next look shows how much.
            if refusal.code.hasSuffix("_incomplete") {
                throw StepRefusal("\(Self.partly) (\(refusal.code)): look before doing it again", inputPosted: true)
            }
            if refusal.code == Self.pageMenu {
                throw StepRefusal("that opens a menu: pick from it with choose #N \"option\"")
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
