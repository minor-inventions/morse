import CoreGraphics
import Foundation

/// Posts pointer and keyboard input at global screen points (top left origin).
public protocol InputDriver: Sendable {
    /// "Background" or "Drive", for the person watching.
    var name: String { get }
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

/// Every event Morse posts carries this in `eventSourceUserData`, so watching for the user's
/// own input can tell it apart.
public let morseInputTag: Int64 = 0x4D4F_5253  // "MORS"

/// Drive mode: real input through the system, as if from the keyboard and mouse. The pointer
/// moves, and keys go to the app in front. Opt-in: it takes the Mac over while it runs.
public struct DriveInput: InputDriver {
    public init() {}

    public var name: String { "Drive" }

    /// Between events, so apps see each one.
    static let gap: Duration = .milliseconds(8)

    private var source: CGEventSource? { CGEventSource(stateID: .hidSystemState) }

    private func post(_ event: CGEvent?) throws {
        guard let event else { throw StepRefusal("macOS refused the input event") }
        event.setIntegerValueField(.eventSourceUserData, value: morseInputTag)
        event.post(tap: .cghidEventTap)
    }

    public func move(to point: CGPoint) async throws {
        try post(
            CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left))
    }

    public func click(at point: CGPoint, button: MouseButton, count: Int) async throws {
        let (down, up, cg) = Self.types(button)
        try await move(to: point)
        try await Task.sleep(for: Self.gap)
        for click in 1...max(1, count) {
            for type in [down, up] {
                let event = CGEvent(
                    mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: cg)
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(click))
                try post(event)
                try await Task.sleep(for: Self.gap)
            }
        }
    }

    public func drag(from start: CGPoint, to end: CGPoint) async throws {
        try await move(to: start)
        try post(
            CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left)
        )
        let steps = 12
        for step in 1...steps {
            try await Task.sleep(for: .milliseconds(16))
            let t = Double(step) / Double(steps)
            let point = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            try post(
                CGEvent(
                    mouseEventSource: source, mouseType: .leftMouseDragged, mouseCursorPosition: point,
                    mouseButton: .left))
        }
        try post(
            CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: end, mouseButton: .left))
    }

    public func scroll(at point: CGPoint, dx: Int, dy: Int) async throws {
        try await move(to: point)
        try await Task.sleep(for: Self.gap)
        // A positive wheel value scrolls up or left.
        try post(
            CGEvent(
                scrollWheelEvent2Source: source, units: .line, wheelCount: 2, wheel1: Int32(-dy), wheel2: Int32(-dx),
                wheel3: 0))
    }

    public func type(_ text: String, pid: Int32?) async throws {
        for piece in Self.pieces(text) {
            switch piece {
            case .key(let name): try await press(KeyChord([], name), pid: pid)
            case .text(let chunk):
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                    let units = Array(chunk.utf16)
                    event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    try post(event)
                }
                try await Task.sleep(for: Self.gap)
            }
        }
    }

    public func press(_ chord: KeyChord, pid: Int32?) async throws {
        guard let code = KeyCodes.codes[chord.key] else { throw StepRefusal("there's no key named \(chord.key)") }
        let flags = Self.flags(chord.modifiers)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)
            event?.flags = flags
            try post(event)
            try await Task.sleep(for: Self.gap)
        }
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
