import AppKit

/// A modifier key on its own, told apart by side: right ⌥ isn't left ⌥.
public enum ModifierKey: String, Codable, CaseIterable, Sendable {
    case function
    case leftControl, rightControl
    case leftOption, rightOption
    case leftShift, rightShift
    case leftCommand, rightCommand

    /// A flags-changed event gives us every key still down. Settings and the
    /// shortcut monitor both need the side-specific bits to recognize a lone key.
    public static func held(in flags: NSEvent.ModifierFlags) -> Set<ModifierKey> {
        Set(allCases.filter { flags.rawValue & UInt($0.mask) != 0 })
    }

    private var mask: Int32 {
        switch self {
        case .function: NX_SECONDARYFNMASK
        case .leftControl: NX_DEVICELCTLKEYMASK
        case .rightControl: NX_DEVICERCTLKEYMASK
        case .leftOption: NX_DEVICELALTKEYMASK
        case .rightOption: NX_DEVICERALTKEYMASK
        case .leftShift: NX_DEVICELSHIFTKEYMASK
        case .rightShift: NX_DEVICERSHIFTKEYMASK
        case .leftCommand: NX_DEVICELCMDKEYMASK
        case .rightCommand: NX_DEVICERCMDKEYMASK
        }
    }

    public var name: String {
        switch self {
        case .function: "🌐 Fn"
        case .leftControl: "Left ⌃"
        case .rightControl: "Right ⌃"
        case .leftOption: "Left ⌥"
        case .rightOption: "Right ⌥"
        case .leftShift: "Left ⇧"
        case .rightShift: "Right ⇧"
        case .leftCommand: "Left ⌘"
        case .rightCommand: "Right ⌘"
        }
    }
}

/// The modifiers in a key combination, either side.
public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = Modifiers(rawValue: 1 << 0)
    public static let option = Modifiers(rawValue: 1 << 1)
    public static let shift = Modifiers(rawValue: 1 << 2)
    public static let command = Modifiers(rawValue: 1 << 3)
}

/// A key Morse listens for: a combination like ⌥Space, or a modifier on its own.
public enum Shortcut: Codable, Hashable, Sendable {
    /// `key` is the Mac's virtual key code (`NSEvent.keyCode`).
    case combo(key: Int, modifiers: Modifiers)
    case modifier(ModifierKey)

    public static let optionSpace = Shortcut.combo(key: 49, modifiers: .option)
    /// The assistant's key, ⌥⇧Space: dictation's key with ⇧ (ADR 0024).
    public static let askKey = Shortcut.combo(key: 49, modifiers: [.option, .shift])
    /// A combination someone can set: it needs ⌃, ⌥ or ⌘. Without one, the
    /// key (or its capital, with ⇧) could no longer be typed.
    public init?(key: Int, modifiers: Modifiers) {
        guard !modifiers.subtracting(.shift).isEmpty else { return nil }
        self = .combo(key: key, modifiers: modifiers)
    }

    /// A modifier on its own, which only counts when pressed and released alone.
    public var isLone: Bool {
        if case .modifier = self { true } else { false }
    }

    /// The name of a lone modifier. Combinations depend on the keyboard
    /// layout, so the app names those.
    public var name: String? {
        if case .modifier(let key) = self { key.name } else { nil }
    }
}

/// The keys for one action (dictating, or asking the assistant, ADR 0037): one key that
/// holds or taps, or separate keys for each.
public struct KeyBindings: Codable, Equatable, Sendable {
    public var one: Shortcut?
    public var separate: Bool
    public var hold: Shortcut?
    public var tap: Shortcut?

    public init(one: Shortcut?, separate: Bool = false, hold: Shortcut? = nil, tap: Shortcut? = nil) {
        self.one = one
        self.separate = separate
        self.hold = hold
        self.tap = tap
    }

    public static let dictate = KeyBindings(one: .optionSpace)

    /// Two keys set to the same shortcut act as one.
    private var isOneKey: Bool { !separate || (hold != nil && hold == tap) }

    public var layout: Trigger.Layout {
        if isOneKey { return .oneKey(lone: (separate ? hold : one)?.isLone ?? false) }
        return .twoKeys(holdLone: hold?.isLone ?? false, tapLone: tap?.isLone ?? false)
    }

    /// The shortcuts in use, by the role each plays.
    public var active: [Trigger.Key: Shortcut] {
        if isOneKey { return (separate ? hold : one).map { [.main: $0] } ?? [:] }
        var keys: [Trigger.Key: Shortcut] = [:]
        keys[.hold] = hold
        keys[.tap] = tap
        return keys
    }

    /// A lone modifier is heard through event monitors, which need Accessibility.
    /// Combinations are system hotkeys and need nothing.
    public var needsAccessibility: Bool { active.values.contains(where: \.isLone) }

    /// The active lone key, for saying it can't be heard; nil if none.
    public var loneKey: Shortcut? {
        let active = active
        return [Trigger.Key.main, .hold, .tap].lazy.compactMap { active[$0] }.first(where: \.isLone)
    }

    /// The key to hold: the hold key, or the one key that does both.
    public var holdKey: Shortcut? { active[.hold] ?? active[.main] }

    /// The key to tap for hands-free: the tap key, or the one key that does both.
    public var tapKey: Shortcut? { active[.tap] ?? active[.main] }

    /// What to do, in a few words, for the popover. `name` names a shortcut: the app
    /// names combinations by keyboard layout.
    public func howTo(_ name: (Shortcut) -> String) -> String {
        let active = active
        if let one = active[.main] {
            return "Hold \(name(one)) and talk, or tap it to talk hands-free."
        }
        let hold = active[.hold].map { "Hold \(name($0)) and talk" }
        let tap = active[.tap].map { "tap \(name($0)) to talk hands-free" }
        let both = [hold, tap].compactMap(\.self).joined(separator: ", or ")
        return both.isEmpty ? "Set a dictation key in Settings." : both.prefix(1).uppercased() + both.dropFirst() + "."
    }

    public var usesFunctionKey: Bool { active.values.contains(.modifier(.function)) }

    public static func load(from defaults: UserDefaults, key: String, default fallback: KeyBindings) -> KeyBindings {
        guard let data = defaults.data(forKey: key) else { return fallback }
        return (try? JSONDecoder().decode(KeyBindings.self, from: data)) ?? fallback
    }

    public func save(to defaults: UserDefaults, key: String) {
        defaults.set(try? JSONEncoder().encode(self), forKey: key)
    }
}

/// Spots a modifier pressed and released on its own. Another key or modifier
/// makes it a chord like ⌥e. The trigger decides whether a click is a chord.
public struct LoneKey: Sendable {
    public enum Change: Equatable, Sendable { case pressed, released, interrupted }

    public let key: ModifierKey
    private var held: Set<ModifierKey> = []
    private var down = false

    public init(_ key: ModifierKey) { self.key = key }

    /// The modifiers now held, after any of them changed.
    @discardableResult
    public mutating func modifiers(_ now: Set<ModifierKey>) -> Change? {
        defer { held = now }
        if down {
            down = now == [key]
            if !now.contains(key) { return .released }
            return down ? nil : .interrupted
        }
        if now == [key] && !held.contains(key) {
            down = true
            return .pressed
        }
        return nil
    }

    /// Keep tracking the release in case this hold has already started dictation.
    public func mouseDown(for role: Trigger.Key) -> Trigger.Event? {
        down ? .mouseDown(role) : nil
    }

    /// A key or click that isn't a modifier. Callers that only need to reset the key can
    /// ignore what it returns.
    @discardableResult
    public mutating func otherInput() -> Change? {
        guard down else { return nil }
        down = false
        return .interrupted
    }
}
