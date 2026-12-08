import Foundation

/// A modifier key on its own, told apart by side: right ⌥ isn't left ⌥.
public enum ModifierKey: String, Codable, CaseIterable, Sendable {
    case function
    case leftControl, rightControl
    case leftOption, rightOption
    case leftShift, rightShift
    case leftCommand, rightCommand

    /// The Mac's virtual key code for it, as `NSEvent.keyCode` reports it.
    public var keyCode: UInt16 {
        switch self {
        case .function: 63
        case .leftControl: 59
        case .rightControl: 62
        case .leftOption: 58
        case .rightOption: 61
        case .leftShift: 56
        case .rightShift: 60
        case .leftCommand: 55
        case .rightCommand: 54
        }
    }

    public init?(keyCode: UInt16) {
        guard let key = Self.allCases.first(where: { $0.keyCode == keyCode }) else { return nil }
        self = key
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
    /// ⌥⇧V: paste the last dictation again. Key 9 is V on QWERTY; the label
    /// names whatever it is on the user's layout.
    public static let optionShiftV = Shortcut.combo(key: 9, modifiers: [.option, .shift])

    /// A single saved shortcut, or nil if the user turned it off. `fallback`
    /// until one is saved.
    public static func load(from defaults: UserDefaults, key: String, default fallback: Shortcut?) -> Shortcut? {
        guard let data = defaults.data(forKey: key) else { return fallback }
        // Saved as off ("null") is nil, not the default; `try?` would flatten the two.
        do {
            return try JSONDecoder().decode(Shortcut?.self, from: data)
        } catch {
            return fallback
        }
    }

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

/// The keys for one action (dictation today, cleanup later): one key that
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

    /// The paste-last shortcut to listen for: nil when a dictation key uses the same
    /// one, since dictation wins.
    public func pasteLast(_ key: Shortcut?) -> Shortcut? {
        active.values.contains { $0 == key } ? nil : key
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

extension Optional where Wrapped == Shortcut {
    /// Saves the shortcut, or that it's off.
    public func save(to defaults: UserDefaults, key: String) {
        defaults.set(try? JSONEncoder().encode(self), forKey: key)
    }
}

/// Spots a modifier pressed and released on its own. Anything else pressed
/// while it's down (a key, another modifier, a click) makes it a chord like
/// ⌥e, which isn't for Morse.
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

    /// A key or click that isn't a modifier. Callers that only need to reset the key can
    /// ignore what it returns.
    @discardableResult
    public mutating func otherInput() -> Change? {
        guard down else { return nil }
        down = false
        return .interrupted
    }
}
