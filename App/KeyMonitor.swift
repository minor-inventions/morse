import AppKit
import KeyboardShortcuts
import MorseKeys

extension KeyboardShortcuts.Name {
    /// The one dictation key, or the hold key when there are two.
    static let dictate = Self("dictate")
    static let dictateTap = Self("dictateTap")
    /// Esc, registered only while Morse is listening, so it doesn't also
    /// reach the app in front.
    static let cancelListening = Self("cancelListening")
    /// The assistant key, ⌥⇧Space, registered only while an assistant model is picked
    /// (docs/adr/0024-the-way-a-request-starts-decides-dictation-or-as.md).
    static let ask = Self("ask")
}

/// Watches for the dictation keys anywhere on the Mac and reports them as
/// `Trigger` events.
///
/// Combinations (⌥Space) are system hotkeys: macOS hands them to Morse and
/// the app in front never sees them. A lone modifier can't be a hotkey, so it's
/// watched with event monitors, which need Accessibility (asked for when a
/// lone key is set; the pill says so when it's missing). Monitors only watch: right ⌥ still reaches the front app.
@MainActor
final class KeyMonitor {
    var onEvent: (Trigger.Event) -> Void = { _ in }
    /// The assistant key went down (true) or up.
    var onAsk: (Bool) -> Void = { _ in }

    /// Ignore every key, while Settings records a new shortcut.
    var paused = false {
        didSet {
            let names: [KeyboardShortcuts.Name] = [.dictate, .dictateTap, .cancelListening, .ask]
            paused ? KeyboardShortcuts.disable(names) : KeyboardShortcuts.enable(names)
        }
    }

    private var lone: [Trigger.Key: LoneKey] = [:]
    private var combos: [KeyboardShortcuts.Name: Trigger.Key] = [:]
    private var monitors: [Any] = []

    init() {
        for name in [KeyboardShortcuts.Name.dictate, .dictateTap] {
            KeyboardShortcuts.onKeyDown(for: name) { [weak self] in self?.combo(name, down: true) }
            KeyboardShortcuts.onKeyUp(for: name) { [weak self] in self?.combo(name, down: false) }
        }
        // Never left on from a previous run that quit while listening.
        KeyboardShortcuts.setShortcut(nil, for: .cancelListening)
        KeyboardShortcuts.onKeyDown(for: .cancelListening) { [weak self] in self?.onEvent(.escape) }
        KeyboardShortcuts.setShortcut(nil, for: .ask)
        KeyboardShortcuts.onKeyDown(for: .ask) { [weak self] in self?.onAsk(true) }
        KeyboardShortcuts.onKeyUp(for: .ask) { [weak self] in self?.onAsk(false) }
    }

    /// The assistant key: ⌥⇧Space while an assistant model is picked, nothing otherwise.
    func useAsk(_ on: Bool) {
        let key = Shortcut.askKey.hotkey
        guard (KeyboardShortcuts.getShortcut(for: .ask) != nil) != on else { return }
        KeyboardShortcuts.setShortcut(on ? key : nil, for: .ask)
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

    /// Start listening for `keys`, replacing whatever was set before.
    func use(_ keys: KeyBindings) {
        lone = [:]
        combos = [:]
        var unused: Set<KeyboardShortcuts.Name> = [.dictate, .dictateTap]
        for (role, shortcut) in keys.active {
            switch shortcut {
            case .modifier(let key):
                lone[role] = LoneKey(key)
            case .combo:
                let name: KeyboardShortcuts.Name = role == .tap ? .dictateTap : .dictate
                KeyboardShortcuts.setShortcut(shortcut.hotkey, for: name)
                combos[name] = role
                unused.remove(name)
            }
        }
        for name in unused { KeyboardShortcuts.setShortcut(nil, for: name) }
        watch(!lone.isEmpty)
    }

    /// Accessibility was just allowed: put the monitors in again, so the lone key is
    /// heard without restarting Morse.
    func rewatch() {
        watch(false)
        watch(!lone.isEmpty)
    }

    /// While listening, Esc belongs to Morse.
    func catchEscape(_ on: Bool) {
        let escape = KeyboardShortcuts.Shortcut(.escape)
        guard (KeyboardShortcuts.getShortcut(for: .cancelListening) != nil) != on else { return }
        KeyboardShortcuts.setShortcut(on ? escape : nil, for: .cancelListening)
    }

    private func combo(_ name: KeyboardShortcuts.Name, down: Bool) {
        guard let role = combos[name] else { return }
        if down { otherInput() }
        onEvent(down ? .down(role) : .up(role))
    }

    private func handle(_ event: NSEvent) {
        guard !paused else { return }
        if event.type == .flagsChanged {
            let held = ModifierKey.held(in: event.modifierFlags)
            for (role, var key) in lone {
                let change = key.modifiers(held)
                lone[role] = key
                switch change {
                case .pressed: onEvent(.down(role))
                case .released: onEvent(.up(role))
                case .interrupted: onEvent(.interrupted(role))
                case nil: break
                }
            }
        } else {
            otherInput()
        }
    }

    /// A key or click that isn't a modifier: any lone modifier held now is part of a chord.
    private func otherInput() {
        for (role, var key) in lone {
            let change = key.otherInput()
            lone[role] = key
            if change == .interrupted { onEvent(.interrupted(role)) }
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
