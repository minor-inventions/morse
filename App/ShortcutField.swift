import MorseKeys
import MorseShell
import SwiftUI

/// The two hold and tap keycaps share one feedback line below the instruction.
enum ShortcutNote: Equatable, Sendable, PreferenceKey {
    case recording
    case conflict(String)

    static let defaultValue: Self? = nil

    static func reduce(value: inout Self?, nextValue: () -> Self?) {
        if value != .recording { value = nextValue() ?? value }
    }

    @MainActor var label: some View {
        Group {
            switch self {
            case .recording: Text("Press a shortcut or Esc to cancel").foregroundStyle(Look.accentText)
            case .conflict(let reason): Text(reason).foregroundStyle(Look.danger)
            }
        }
        .font(Look.callout)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// A button that shows a shortcut and records a new one: a combination like
/// ⌃⇧D, or a modifier pressed and released on its own, like right ⌥.
struct ShortcutField: View {
    @Binding var shortcut: Shortcut?
    let monitor: KeyMonitor
    /// Why a new shortcut can't be used (the other action's key, one of macOS's), or nil.
    let refuse: (Shortcut) -> String?

    /// Only page headers offer presets alongside direct recording.
    struct Quick {
        let title: String
        let presets: [Shortcut]
        let options: (() -> Void)?
    }
    var quick: Quick?
    @Environment(\.isEnabled) private var isEnabled
    @State private var refusal: String?
    @State private var recording = false
    @State private var overFace = false
    @State private var events: Any?
    @State private var modifiers = ModifierKey.allCases.map(LoneKey.init)
    @State private var keyCap = PaperAnchor()

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            let label =
                recording && (quick == nil || shortcut == nil) ? "Press keys…" : shortcut?.label ?? "Click to set"
            HStack(spacing: 0) {
                Button {
                    recording ? stop() : start()
                } label: {
                    Text(label)
                        .lineLimit(1)
                        .padding(.horizontal, Look.Space.x8)
                        .frame(minWidth: quick == nil ? Look.shortcutWidth : nil, minHeight: Look.Space.x24)
                        .contentShape(.rect)
                }
                .onHover { overFace = $0 }
                .accessibilityLabel((recording ? "Cancel recording " : "Record ") + (quick?.title ?? "shortcut"))
                .accessibilityValue(label)
                .help(recording ? "Press a shortcut or Escape to cancel" : "Click to record a shortcut")
                if let quick {
                    VerticalHairline().frame(height: Look.Space.x12)
                    suggestions(quick)
                }
            }
            .buttonStyle(.plain)
            .modifier(KeySurface(highlighted: recording))
            .background(PaperAnchorReader(anchor: keyCap))
            if quick == nil, let refusal { ShortcutNote.conflict(refusal).label }
        }
        .preference(key: ShortcutNote.self, value: note)
        .onDisappear(perform: stop)
        .onChange(of: isEnabled) { if !isEnabled { stop() } }
        // Switching to another app mid-recording would leave dictation paused.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private var note: ShortcutNote? {
        guard quick != nil else { return nil }
        if let refusal { return .conflict(refusal) }
        return recording ? .recording : nil
    }

    private func suggestions(_ quick: Quick) -> some View {
        // The current key first, then the suggestions, in a fixed order; the actions below.
        let keys = (shortcut.map { [$0] } ?? []) + quick.presets
        var rows = keys.map { PickList.Row.choice(id: $0.label, name: $0.label) }
        rows.append(.action(id: "record", name: "Record shortcut…"))
        if quick.options != nil { rows.append(.action(id: "options", name: "Hold and tap settings…")) }
        return PaperPicker(
            title: "Suggestions for " + quick.title, rows: rows, current: shortcut?.label,
            faces: { $0.isAction ? .text : .key }, anchor: keyCap
        ) { pick in
            switch pick {
            case .choice(let label): if let key = keys.first(where: { $0.label == label }) { set(key) }
            case .action("record"): start()
            case .action: Self.stopCurrent?(); quick.options?()
            }
        } label: { open in
            Image(systemName: "chevron.down").font(Look.caption)
                .frame(width: Look.Space.x24, height: Look.Space.x24)
                .background(open ? Look.selected : Color.clear, in: .rect(cornerRadius: Look.Radius.sm))
                .contentShape(.rect)
        }
        .accessibilityLabel("Suggestions for " + quick.title)
        .help(quick.options == nil ? "Choose a shortcut" : "Choose a shortcut or set separate hold and tap keys")
    }

    /// The field recording now, if any: starting another one stops it.
    @MainActor private static var stopCurrent: (() -> Void)?

    private func start() {
        guard AppDefaults.launch.acceptsInput else { return }
        Self.stopCurrent?()
        Self.stopCurrent = stop
        refusal = nil
        recording = true
        monitor.paused = true
        modifiers = ModifierKey.allCases.map(LoneKey.init)
        // Clicking out of a keycap must also release the global shortcuts, even
        // when the next control is in this window and it never resigns key.
        let mask: NSEvent.EventTypeMask = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        events = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            guard event.type == .keyDown || event.type == .flagsChanged else {
                // The button handles a second click on release. Stopping on
                // mouse-down too would make that same click start over.
                if event.type == .leftMouseDown && overFace { return event }
                stop()
                return event
            }
            return record(event) ? nil : event
        }
    }

    private func stop() {
        guard recording else { return }
        recording = false
        Self.stopCurrent = nil
        monitor.paused = false
        if let events { NSEvent.removeMonitor(events) }
        events = nil
    }

    /// Whether the event was used up while recording.
    private func record(_ event: NSEvent) -> Bool {
        if event.type == .keyDown {
            for index in modifiers.indices { _ = modifiers[index].otherInput() }
            if event.keyCode == 53 && Modifiers(event.modifierFlags).isEmpty {
                stop()  // Esc: keep what was there
            } else if let combo = Shortcut(key: event.keyCode, flags: event.modifierFlags) {
                set(combo)
            } else {
                explain("Add ⌃, ⌥ or ⌘ to that key.")
            }
            return true
        }
        let held = ModifierKey.held(in: event.modifierFlags)
        for index in modifiers.indices where modifiers[index].modifiers(held) == .released {
            set(.modifier(modifiers[index].key))
        }
        return false
    }

    /// Keeps `new`, or refuses it with a beep and one line for a few seconds.
    private func set(_ new: Shortcut) {
        Self.stopCurrent?()
        guard let why = refuse(new) else {
            refusal = nil
            shortcut = new
            return
        }
        explain(why)
    }

    private func explain(_ why: String) {
        NSSound.beep()
        refusal = why
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: why, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        Task {
            try? await Task.sleep(for: .seconds(4))
            if refusal == why { refusal = nil }
        }
    }
}
