import AppKit
import KeyboardShortcuts
import MorseKeys
import MorsePipeline

extension KeyboardShortcuts.Name {
    /// The one dictation key, or the hold key when there are two.
    static let dictate = Self("dictate")
    static let dictateTap = Self("dictateTap")
    /// The same for cleanup.
    static let cleanup = Self("cleanup")
    static let cleanupTap = Self("cleanupTap")
    static let actionKeys: [KeyboardShortcuts.Name] = [.dictate, .dictateTap, .cleanup, .cleanupTap]

    /// The system hotkey name for one key of one action.
    static func of(_ mode: Mode, _ key: Trigger.Key) -> Self {
        switch (mode, key) {
        case (.dictate, .tap): .dictateTap
        case (.dictate, _): .dictate
        case (.clean, .tap): .cleanupTap
        case (.clean, _): .cleanup
        }
    }
    /// Esc, registered only while Morse is listening, so it doesn't also
    /// reach the app in front.
    static let cancelListening = Self("cancelListening")
}

/// Watches for each action's keys (dictate, clean up) anywhere on the Mac and
/// reports them as `Trigger` events for that action.
///
/// Combinations (⌥Space) are system hotkeys: macOS hands them to Morse and
/// the app in front never sees them. A lone modifier can't be a hotkey, so it's
/// watched with event monitors, which Accessibility (already granted, for
/// pasting) allows. Monitors only watch: right ⌥ still reaches the front app.
@MainActor
final class KeyMonitor {
    /// Which action's key it was (nil for Esc, which belongs to whichever is listening).
    var onEvent: (Mode?, Trigger.Event) -> Void = { _, _ in }

    /// One key of one action.
    private struct Slot: Hashable {
        var mode: Mode
        var key: Trigger.Key
    }

    /// Ignore every key, while Settings records a new shortcut.
    var paused = false {
        didSet {
            let names = KeyboardShortcuts.Name.actionKeys + [.cancelListening]
            paused ? KeyboardShortcuts.disable(names) : KeyboardShortcuts.enable(names)
        }
    }

    private var lone: [Slot: LoneKey] = [:]
    private var combos: [KeyboardShortcuts.Name: Slot] = [:]
    private var monitors: [Any] = []

    init() {
        for name in KeyboardShortcuts.Name.actionKeys {
            KeyboardShortcuts.onKeyDown(for: name) { [weak self] in self?.combo(name, down: true) }
            KeyboardShortcuts.onKeyUp(for: name) { [weak self] in self?.combo(name, down: false) }
        }
        // Never left on from a previous run that quit while listening.
        KeyboardShortcuts.setShortcut(nil, for: .cancelListening)
        KeyboardShortcuts.onKeyDown(for: .cancelListening) { [weak self] in self?.onEvent(nil, .escape) }
    }

    /// Watching every key and click is only needed for a lone modifier, to
    /// tell right ⌥ alone from ⌥e. With only combinations set, nothing is watched.
    private func watch(_ on: Bool) {
        guard on == monitors.isEmpty else { return }
        guard on else {
            monitors.forEach(NSEvent.removeMonitor)
            return monitors = []
        }
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: mask,
            handler: { [weak self] event in
                // Global monitors call back on the main thread.
                MainActor.assumeIsolated { self?.handle(event) }
            })
        {
            monitors.append(global)
        }
        // Settings is Morse's own window: global monitors don't see keys typed there.
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: mask,
            handler: { [weak self] event in
                self?.handle(event)
                return event
            })
        {
            monitors.append(local)
        }
    }

    /// Start listening for each action's keys, replacing whatever was set before.
    func use(_ keys: [Mode: KeyBindings]) {
        lone = [:]
        combos = [:]
        var unused = Set(KeyboardShortcuts.Name.actionKeys)
        for (mode, bindings) in keys {
            for (role, shortcut) in bindings.active {
                let slot = Slot(mode: mode, key: role)
                switch shortcut {
                case .modifier(let key):
                    lone[slot] = LoneKey(key)
                case .combo:
                    let name = KeyboardShortcuts.Name.of(mode, role)
                    KeyboardShortcuts.setShortcut(shortcut.hotkey, for: name)
                    combos[name] = slot
                    unused.remove(name)
                }
            }
        }
        for name in unused { KeyboardShortcuts.setShortcut(nil, for: name) }
        watch(!lone.isEmpty)
    }

    /// While listening, Esc belongs to Morse.
    func catchEscape(_ on: Bool) {
        let escape = KeyboardShortcuts.Shortcut(.escape)
        guard (KeyboardShortcuts.getShortcut(for: .cancelListening) != nil) != on else { return }
        KeyboardShortcuts.setShortcut(on ? escape : nil, for: .cancelListening)
    }

    private func combo(_ name: KeyboardShortcuts.Name, down: Bool) {
        guard let slot = combos[name] else { return }
        if down { otherInput() }
        onEvent(slot.mode, down ? .down(slot.key) : .up(slot.key))
    }

    private func handle(_ event: NSEvent) {
        guard !paused else { return }
        if event.type == .flagsChanged {
            let held = ModifierKey.held(in: event.modifierFlags)
            for (slot, var key) in lone {
                let change = key.modifiers(held)
                lone[slot] = key
                switch change {
                case .pressed: onEvent(slot.mode, .down(slot.key))
                case .released: onEvent(slot.mode, .up(slot.key))
                case .interrupted: onEvent(slot.mode, .interrupted(slot.key))
                case nil: break
                }
            }
        } else {
            otherInput()
        }
    }

    /// A key or click that isn't a modifier: any lone modifier held now is part of a chord.
    private func otherInput() {
        for (slot, var key) in lone {
            let change = key.otherInput()
            lone[slot] = key
            if change == .interrupted { onEvent(slot.mode, .interrupted(slot.key)) }
        }
    }
}

extension ModifierKey {
    /// Which modifiers are down, by side, from an event's flags.
    static func held(in flags: NSEvent.ModifierFlags) -> Set<ModifierKey> {
        // Side-specific bits from IOKit's NX_DEVICE*KEYMASK.
        let sides: [(ModifierKey, UInt)] = [
            (.leftControl, 0x0001), (.leftShift, 0x0002), (.rightShift, 0x0004), (.leftCommand, 0x0008),
            (.rightCommand, 0x0010), (.leftOption, 0x0020), (.rightOption, 0x0040), (.rightControl, 0x2000),
        ]
        var held = Set(sides.filter { flags.rawValue & $0.1 != 0 }.map(\.0))
        if flags.contains(.function) { held.insert(.function) }
        return held
    }
}

extension Shortcut {
    /// The system hotkey for a combination.
    var hotkey: KeyboardShortcuts.Shortcut? {
        guard case .combo(let key, let modifiers) = self else { return nil }
        return KeyboardShortcuts.Shortcut(KeyboardShortcuts.Key(rawValue: key), modifiers: modifiers.flags)
    }

    /// How it's shown in Settings and the popover: "⌥Space", "Right ⌥".
    @MainActor var label: String {
        if let name { return name }
        return hotkey?.description ?? "?"
    }

    init?(key: UInt16, flags: NSEvent.ModifierFlags) {
        self.init(key: Int(key), modifiers: Modifiers(flags))
    }
}

extension Modifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.command) { insert(.command) }
    }

    var flags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if contains(.control) { flags.insert(.control) }
        if contains(.option) { flags.insert(.option) }
        if contains(.shift) { flags.insert(.shift) }
        if contains(.command) { flags.insert(.command) }
        return flags
    }
}
