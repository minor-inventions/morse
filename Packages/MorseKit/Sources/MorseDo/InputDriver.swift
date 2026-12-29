import CoreGraphics
import Foundation

/// Posts pointer and keyboard input at global screen points (top left origin).
public protocol InputDriver: Sendable {
    /// Whether keys and typing reach the app with the `pid` they're given even when it isn't
    /// in front (Background), rather than the app in front (Drive).
    var reachesBehind: Bool { get }
    func move(to point: CGPoint) async throws
    func click(at point: CGPoint, button: MouseButton, count: Int) async throws
    func drag(from start: CGPoint, to end: CGPoint) async throws
    /// Lines; positive `dy` scrolls down, positive `dx` right.
    func scroll(at point: CGPoint, dx: Int, dy: Int) async throws
    /// Types into the focused element of the app with `pid` (Background), or of the app in
    /// front (Drive).
    func type(_ text: String, pid: Int32?) async throws
    func press(_ chord: KeyChord, pid: Int32?) async throws
    /// Gets ready to act in the app with `pid` while the planner writes, if that saves time.
    func prepare(pid: Int32?) async
    /// Ends the driver's session, if it keeps one.
    func stop() async
}

extension InputDriver {
    public var reachesBehind: Bool { false }
    public func prepare(pid: Int32?) async {}
    public func stop() async {}
}

/// Direct opens and Accessibility presses must never turn into pointer or keyboard input.
public struct ControlsOnly: InputDriver {
    public let reachesBehind: Bool
    public init(reachesBehind: Bool) { self.reachesBehind = reachesBehind }

    private var unavailable: StepRefusal { StepRefusal("This command needs a visible control.") }
    public func move(to point: CGPoint) async throws { throw unavailable }
    public func click(at point: CGPoint, button: MouseButton, count: Int) async throws { throw unavailable }
    public func drag(from start: CGPoint, to end: CGPoint) async throws { throw unavailable }
    public func scroll(at point: CGPoint, dx: Int, dy: Int) async throws { throw unavailable }
    public func type(_ text: String, pid: Int32?) async throws { throw unavailable }
    public func press(_ chord: KeyChord, pid: Int32?) async throws { throw unavailable }
}

/// Every event Morse posts carries this in `eventSourceUserData`, so watching for the user's
/// own input can tell it apart.
public let morseInputTag: Int64 = 0x4D4F_5253  // "MORS"

/// Drive mode: real input through the system, as if from the keyboard and mouse. The pointer
/// moves, and keys go to the app in front. Opt-in: it takes the Mac over while it runs.
/// Keys are posted to that app's process, past the system's hotkeys: Morse's own (Esc while it
/// works, its keys) would otherwise catch a key it presses as the user's.
public struct DriveInput: InputDriver {
    private let feedback: (@Sendable (DriveFeedback) -> Void)?
    private let calls: DriveCalls

    public init(feedback: (@Sendable (DriveFeedback) -> Void)? = nil) {
        self.init(calls: DriveCalls(cursor: { CGEvent(source: nil)?.location }), feedback: feedback)
    }
    init(calls: DriveCalls, feedback: (@Sendable (DriveFeedback) -> Void)? = nil) {
        self.calls = calls
        self.feedback = feedback
    }

    /// Between events, so apps see each one.
    static let gap: Duration = .milliseconds(8)

    /// A stop cuts the pause short but never throws here: every button or key pressed is released.
    private func pause(_ duration: Duration = gap) async { await calls.pause(duration) }

    private static let refused = "macOS refused the input event"

    /// To `pid`'s process when given (keys), otherwise through the system (the pointer).
    private func send(_ event: CGEvent, to pid: Int32? = nil, dropping: Bool = false) {
        event.setIntegerValueField(.eventSourceUserData, value: morseInputTag)
        calls.post(event, pid)
        if let feedback, let sample = DriveFeedback(event, dropping: dropping) { feedback(sample) }
    }

    private func mouse(_ type: CGEventType, at point: CGPoint, _ button: CGMouseButton = .left) throws -> CGEvent {
        guard let event = calls.mouse(type, point, button) else { throw StepRefusal(Self.refused) }
        return event
    }

    public func move(to point: CGPoint) async throws {
        let move = try mouse(.mouseMoved, at: point)
        try GatedExecutor.stillWanted()
        send(move)
    }

    /// `event`, made earlier, with the modifiers the user holds now: one let go since then, like the
    /// ones in Morse's own shortcut, would otherwise make a click a Control-click.
    private func current(_ event: CGEvent) -> CGEvent {
        event.flags = calls.flags()
        return event
    }

    // A click or drag makes every event before it sends any: a button that goes down always comes
    // up, and nothing is left to refuse by then. Before that at most the pointer moved, which
    // presses nothing and can be done again, so those refusals don't say input was posted.

    // AppKit's monitor can trail the physical pointer. Check again before
    // committing a positioned event. Never steer a displaced drag back.
    private func checkPointer(_ point: CGPoint, posted: Bool, checkWindow: Bool = true) throws {
        if checkWindow, let target = RunReplies.current?.pointerTarget, calls.topmost(point) != target {
            throw StepRefusal("the window under the pointer changed", inputPosted: posted)
        }
        if posted { try Task.checkCancellation() } else { try GatedExecutor.stillWanted() }
        let displaced = RunReplies.current?.displaced == true
        if !displaced {
            guard let cursor = calls.cursor else { return }
            if let actual = cursor(), abs(actual.x - point.x) <= 1, abs(actual.y - point.y) <= 1 { return }
        }
        if !displaced { RunReplies.current?.cursorDrifted() }
        throw StepRefusal("pointer moved: check the screen before continuing", inputPosted: posted)
    }

    private func release(_ up: CGEvent) throws {
        let intended = up.location
        if let point = calls.cursor?() { up.location = point }
        send(current(up))
        // The application may commit on either down or up. Never describe a
        // displaced release as a completed click, even for a single click.
        let shifted = abs(up.location.x - intended.x) > 1 || abs(up.location.y - intended.y) > 1
        if shifted { RunReplies.current?.cursorDrifted() }
        if shifted || RunReplies.current?.displaced == true {
            try Task.checkCancellation()
            throw StepRefusal("the pointer moved during the click", inputPosted: true)
        }
    }

    /// A stop ends it between clicks. A correction only keeps it from starting.
    public func click(at point: CGPoint, button: MouseButton, count: Int) async throws {
        let (down, up, cg) = Self.types(button)
        let clicks = try (1...max(1, count)).map { click in
            let events = (down: try mouse(down, at: point, cg), up: try mouse(up, at: point, cg))
            for event in [events.down, events.up] {
                event.setIntegerValueField(.mouseEventClickState, value: Int64(click))
            }
            return events
        }
        try await move(to: point)
        await pause()
        var landed = false
        for click in clicks {
            let down = current(click.down)
            try checkPointer(point, posted: landed)
            send(down)
            landed = true
            await pause()
            try release(click.up)
            await pause()
        }
    }

    /// On explicit cancellation, return to the origin before releasing. If the
    /// user has the pointer, release in place without posting another drag.
    public func drag(from start: CGPoint, to end: CGPoint) async throws {
        let press = try mouse(.leftMouseDown, at: start)
        let steps = 12
        let path = try (1...steps).map { step in
            let t = Double(step) / Double(steps)
            return try mouse(
                .leftMouseDragged, at: CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
        }
        let drop = try mouse(.leftMouseUp, at: end)
        let back = (drag: try mouse(.leftMouseDragged, at: start), drop: try mouse(.leftMouseUp, at: start))
        try await move(to: start)
        if calls.cursor != nil { await pause() }
        let down = current(press)
        try checkPointer(start, posted: false)
        var last = start
        send(down)
        do {
            for step in path {
                await pause(.milliseconds(16))
                let step = current(step)
                try checkPointer(last, posted: true, checkWindow: false)
                send(step)
                last = step.location
            }
            let drop = current(drop)
            if calls.cursor != nil { await pause() }
            try checkPointer(last, posted: true)
            send(drop, dropping: true)
        } catch {
            if error is StepRefusal || RunReplies.current?.displaced == true {
                back.drop.location = calls.cursor?() ?? last
                send(current(back.drop), dropping: true)
                throw error
            }
            send(current(back.drag))
            send(current(back.drop), dropping: true)
            throw error
        }
    }

    public func scroll(at point: CGPoint, dx: Int, dy: Int) async throws {
        try await move(to: point)
        await pause()
        // Made only now, since it goes where the pointer is as it's made, with the modifiers held
        // then. A positive wheel value scrolls up or left.
        guard let scroll = calls.scroll(Int32(-dy), Int32(-dx)) else { throw StepRefusal(Self.refused) }
        try checkPointer(point, posted: false)
        send(scroll)
    }

    /// A stop ends typing between pieces. A correction only keeps it from starting.
    public func type(_ text: String, pid: Int32?) async throws {
        var landed = false
        for piece in Self.pieces(text) {
            try Task.checkCancellation()
            let key: Keystroke
            do {
                key = try keystroke(piece)
            } catch let refusal as StepRefusal where landed {
                // Maybe a return that sent: never to be typed again whole.
                throw StepRefusal(
                    "only part of it was typed (\(refusal.reason)): look before typing it again", inputPosted: true)
            }
            // Making the events takes time too: a stop meanwhile still keeps this piece back.
            if landed {
                try Task.checkCancellation()
                if RunReplies.current?.displaced == true {
                    throw StepRefusal("typing interrupted: check the field before continuing", inputPosted: true)
                }
            } else {
                try GatedExecutor.stillWanted()
            }
            await send(key, to: pid)
            landed = true
        }
    }

    public func press(_ chord: KeyChord, pid: Int32?) async throws {
        try Task.checkCancellation()
        let key = try keystroke(chord)
        try GatedExecutor.stillWanted()
        await send(key, to: pid)
    }

    /// One key's two events, both made before either is sent: one that goes down always comes up.
    private struct Keystroke {
        let down: CGEvent
        let up: CGEvent
        /// Whether it stays down for a gap. A piece of text doesn't.
        let held: Bool
    }

    private func send(_ key: Keystroke, to pid: Int32?) async {
        send(key.down, to: pid)
        if key.held { await pause() }
        send(key.up, to: pid)
        await pause()
    }

    private func keystroke(_ piece: Piece) throws -> Keystroke {
        switch piece {
        case .key(let name): return try keystroke(KeyChord([], name))
        case .text(let chunk):
            // Text, never a shortcut, whatever modifier the user still holds.
            let key = try keystroke(0, flags: [], held: false)
            let units = Array(chunk.utf16)
            for event in [key.down, key.up] {
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
            return key
        }
    }

    private func keystroke(_ chord: KeyChord) throws -> Keystroke {
        guard let code = KeyCodes.codes[chord.key] else { throw StepRefusal("there's no key named \(chord.key)") }
        return try keystroke(code, flags: Self.flags(chord.modifiers), held: true)
    }

    private func keystroke(_ code: CGKeyCode, flags: CGEventFlags, held: Bool) throws -> Keystroke {
        guard let down = calls.key(code, true), let up = calls.key(code, false) else {
            throw StepRefusal(Self.refused)
        }
        down.flags = flags
        up.flags = flags
        return Keystroke(down: down, up: up, held: held)
    }

    static func types(_ button: MouseButton) -> (CGEventType, CGEventType, CGMouseButton) {
        switch button {
        case .left: (.leftMouseDown, .leftMouseUp, .left)
        case .right: (.rightMouseDown, .rightMouseUp, .right)
        case .middle: (.otherMouseDown, .otherMouseUp, .center)
        }
    }

    static func flags(_ modifiers: [KeyChord.Modifier]) -> CGEventFlags {
        var flags: CGEventFlags = []
        for modifier in modifiers {
            switch modifier {
            case .command: flags.insert(.maskCommand)
            case .control: flags.insert(.maskControl)
            case .option: flags.insert(.maskAlternate)
            case .shift: flags.insert(.maskShift)
            case .function: flags.insert(.maskSecondaryFn)
            }
        }
        return flags
    }

    enum Piece: Equatable {
        case text(String)
        case key(String)
    }

    /// Text in chunks of at most `longest` UTF-16 units (20 is what a key event carries), with
    /// line breaks and tabs as the keys that make them.
    static func pieces(_ text: String, longest: Int = 20) -> [Piece] {
        var pieces: [Piece] = []
        var chunk = ""
        func flush() {
            if !chunk.isEmpty { pieces.append(.text(chunk)) }
            chunk = ""
        }
        for character in text {
            if character.isNewline {
                flush()
                pieces.append(.key("return"))
            } else if character == "\t" {
                flush()
                pieces.append(.key("tab"))
            } else {
                if chunk.utf16.count + character.utf16.count > longest { flush() }
                chunk.append(character)
            }
        }
        flush()
        return pieces
    }
}
