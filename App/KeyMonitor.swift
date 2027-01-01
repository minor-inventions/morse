import AppKit
import Carbon
import KeyboardShortcuts
import MorseKeys

extension KeyboardShortcuts.Name {
    /// Each action's one key, or its hold key when there are two.
    static let dictate = Self("dictate")
    static let dictateTap = Self("dictateTap")
    /// Named for the Assistant that used it before.
    static let search = Self("controlMac")
    static let meetingHighlight = Self("meetingHighlight")
    static let meetingQuickNote = Self("meetingQuickNote")
    /// Esc, registered only while Morse is listening, so it doesn't also
    /// reach the app in front.
    static let cancelListening = Self("cancelListening")

    /// The name for `action`'s key in `role`.
    static func of(_ action: Action, _ role: Trigger.Key) -> Self {
        switch (action, role) {
        case (.dictate, .tap): .dictateTap
        case (.dictate, _): .dictate
        }
    }

    static let actionKeys: [Self] = [.dictate, .dictateTap]
}

/// Watches for each action's keys anywhere on the Mac and reports them as `Trigger`
/// events, with the action they belong to.
///
/// Combinations (⌥Space) are system hotkeys: macOS hands them to Morse and
/// the app in front never sees them. A lone modifier can't be a hotkey, so it's
/// watched with event monitors, which need Accessibility (asked for when a
/// lone key is set; the pill says so when it's missing). Monitors only watch: right ⌥ still reaches the front app.
@MainActor
final class KeyMonitor {
    /// A key event, and the action whose key it was. Esc has no action: it goes to
    /// whichever is listening.
    var onEvent: (Trigger.Event, Action?) -> Void = { _, _ in }
    var onSearch: () -> Void = {}
    var onHighlight: () -> Void = {}
    var onQuickNote: () -> Void = {}

    private let enabled = AppDefaults.launch.acceptsInput

    /// Ignore every key, while Settings records a new shortcut.
    var paused = false {
        didSet {
            guard enabled else { return }
            let names = KeyboardShortcuts.Name.actionKeys + [.cancelListening, .search]
            paused ? KeyboardShortcuts.disable(names) : KeyboardShortcuts.enable(names)
            registerMeetingKeys()
        }
    }

    /// Re-register after Dev exits. A shortcut editor already does this when it closes.
    func reclaimShortcuts() {
        guard enabled, !paused else { return }
        paused = true
        paused = false
    }

    /// One lone key per action and role.
    private struct Role: Hashable {
        let action: Action
        let key: Trigger.Key
    }

    private var lone: [Role: LoneKey] = [:]
    private var combos: [KeyboardShortcuts.Name: Role] = [:]
    private var monitors: [Any] = []
    private var meetingKeys: MeetingKeys?
    private var pressed = Set<KeyboardShortcuts.Name>()

    init() {
        guard enabled else { return }
        // KeyboardShortcuts remembers registrations, even after a quit in the middle of a call.
        registerMeetingKeys()
        for name in [KeyboardShortcuts.Name.meetingHighlight, .meetingQuickNote] {
            KeyboardShortcuts.onKeyDown(for: name) { [weak self] in
                guard let self, meetingKeys != nil, !paused, pressed.insert(name).inserted else { return }
                otherInput()
                if name == .meetingHighlight { onHighlight() } else { onQuickNote() }
            }
            KeyboardShortcuts.onKeyUp(for: name) { [weak self] in self?.pressed.remove(name) }
        }
        KeyboardShortcuts.onKeyDown(for: .search) { [weak self] in
            self?.otherInput()
            self?.onSearch()
        }
        for name in KeyboardShortcuts.Name.actionKeys {
            KeyboardShortcuts.onKeyDown(for: name) { [weak self] in self?.combo(name, down: true) }
            KeyboardShortcuts.onKeyUp(for: name) { [weak self] in self?.combo(name, down: false) }
        }
        // Never left on from a previous run that quit while listening.
        KeyboardShortcuts.setShortcut(nil, for: .cancelListening)
        KeyboardShortcuts.onKeyDown(for: .cancelListening) { [weak self] in self?.onEvent(.escape, nil) }
    }

    func useSearch(_ shortcut: Shortcut?) {
        guard enabled else { return }
        KeyboardShortcuts.setShortcut(shortcut?.hotkey, for: .search)
    }

    func useMeetingKeys(_ keys: MeetingKeys?) {
        guard enabled, meetingKeys != keys else { return }
        meetingKeys = keys
        registerMeetingKeys()
    }

    private func registerMeetingKeys() {
        func register(_ name: KeyboardShortcuts.Name, _ key: Shortcut?) {
            let hotkey = paused ? nil : key?.hotkey
            guard KeyboardShortcuts.getShortcut(for: name) != hotkey else { return }
            pressed.remove(name)
            KeyboardShortcuts.setShortcut(hotkey, for: name)
        }
        register(.meetingHighlight, meetingKeys?.highlight)
        register(.meetingQuickNote, meetingKeys?.quickNote)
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

    /// Start listening for `action`'s `keys`, replacing what it had before. Empty keys
    /// (`KeyBindings(one: nil)`) turn the action's keys off.
    func use(_ keys: KeyBindings, for action: Action) {
        guard enabled else { return }
        lone = lone.filter { $0.key.action != action }
        combos = combos.filter { $0.value.action != action }
        var unused: Set<KeyboardShortcuts.Name> = [.of(action, .main), .of(action, .tap)]
        for (role, shortcut) in keys.active {
            let at = Role(action: action, key: role)
            switch shortcut {
            case .modifier(let key):
                lone[at] = LoneKey(key)
            case .combo:
                let name = KeyboardShortcuts.Name.of(action, role)
                KeyboardShortcuts.setShortcut(shortcut.hotkey, for: name)
                combos[name] = at
                unused.remove(name)
            }
        }
        for name in unused { KeyboardShortcuts.setShortcut(nil, for: name) }
        watch(!lone.isEmpty)
    }

    /// Accessibility was just allowed: put the monitors in again, so the lone key is
    /// heard without restarting Morse.
    func rewatch() {
        guard enabled else { return }
        watch(false)
        watch(!lone.isEmpty)
    }

    /// While listening, Esc belongs to Morse.
    func catchEscape(_ on: Bool) {
        guard enabled else { return }
        let escape = KeyboardShortcuts.Shortcut(.escape)
        guard (KeyboardShortcuts.getShortcut(for: .cancelListening) != nil) != on else { return }
        KeyboardShortcuts.setShortcut(on ? escape : nil, for: .cancelListening)
    }

    private func combo(_ name: KeyboardShortcuts.Name, down: Bool) {
        guard let role = combos[name] else { return }
        if down { otherInput() }
        onEvent(down ? .down(role.key) : .up(role.key), role.action)
    }

    private func handle(_ event: NSEvent) {
        guard !paused else { return }
        if event.type == .flagsChanged {
            let held = ModifierKey.held(in: event.modifierFlags)
            for (role, var key) in lone {
                let change = key.modifiers(held)
                lone[role] = key
                switch change {
                case .pressed: onEvent(.down(role.key), role.action)
                case .released: onEvent(.up(role.key), role.action)
                case .interrupted: onEvent(.interrupted(role.key), role.action)
                case nil: break
                }
            }
        } else {
            otherInput(mouseDown: event.type != .keyDown)
        }
    }

    /// Only the dictation trigger can keep a hold through a mouse click.
    private func otherInput(mouseDown: Bool = false) {
        for (role, var key) in lone {
            if mouseDown, role.action == .dictate {
                if let event = key.mouseDown(for: role.key) { onEvent(event, role.action) }
                continue
            }
            let change = key.otherInput()
            lone[role] = key
            if change == .interrupted { onEvent(.interrupted(role.key), role.action) }
        }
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

/// macOS's own shortcuts that are turned on (Spotlight, input sources, Mission Control…), so
/// Settings can refuse them for Morse's keys. Read from the system's list: no permission,
/// no prompt.
enum SystemShortcuts {
    static func enabled() -> Set<Shortcut> {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
            let entries = list?.takeRetainedValue() as? [[String: Any]]
        else { return [] }
        var found = Set<Shortcut>()
        for entry in entries {
            guard (entry[kHISymbolicHotKeyEnabled] as? Bool) == true,
                let code = entry[kHISymbolicHotKeyCode] as? Int, code != 0xFFFF,
                let carbon = entry[kHISymbolicHotKeyModifiers] as? Int
            else { continue }
            var modifiers: Modifiers = []
            if carbon & controlKey != 0 { modifiers.insert(.control) }
            if carbon & optionKey != 0 { modifiers.insert(.option) }
            if carbon & shiftKey != 0 { modifiers.insert(.shift) }
            if carbon & cmdKey != 0 { modifiers.insert(.command) }
            if let shortcut = Shortcut(key: code, modifiers: modifiers) { found.insert(shortcut) }
        }
        return found
    }
}
