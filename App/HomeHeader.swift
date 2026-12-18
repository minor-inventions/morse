import MorseKeys
import SwiftUI

/// Turning Dictation off never erases its shortcut.
struct FeatureSwitch: View {
    @Bindable var model: AppModel
    let page: MainView.Page

    var body: some View {
        NativeSwitch(title: "Enable " + page.title, isOn: $model.dictationEnabled)
            .fixedSize()
            .help((model.dictationEnabled ? "Turn off " : "Turn on ") + page.title)
    }
}

/// Only the keycap is interactive. Its face records a shortcut, and its
/// chevron offers suggestions or the full editor for separate keys.
struct HomeHeader: View {
    @Bindable var model: AppModel
    let page: MainView.Page
    let empty: Bool
    @State private var editing = false

    private let action = Action.dictate

    var body: some View {
        let active = model.dictationEnabled
        let keys = $model.keys
        HStack(alignment: .firstTextBaseline, spacing: Look.Space.x6) {
            if AppDefaults.launch == .companion {
                Text(AppDefaults.companionStatus)
            } else if keys.wrappedValue.separate {
                if !active { Text("Off ·") }
                Text("Hold")
                cap(keys.hold, role: "hold")
                Text("Tap")
                cap(keys.tap, role: "tap")
            } else {
                if !active { Text("Off ·") }
                let hint = active && keys.wrappedValue.one != nil
                if hint { Text("Hold") }
                cap(keys.one)
                if hint { Text("to dictate") }
            }
        }
        .font(empty ? Look.reading : Look.body)
        .foregroundStyle(empty && active ? Look.ink : Look.windowHint)
        .overlayPreferenceValue(ShortcutNote.self, alignment: .topLeading) { note in
            note?.label.fixedSize().offset(y: Look.Space.x24 + Look.Space.x4).allowsHitTesting(false)
        }
        .popover(isPresented: $editing, arrowEdge: .bottom) {
            ShortcutEditor(model: model, action: action, title: page.title)
        }
    }

    private func cap(_ key: Binding<Shortcut?>, role: String? = nil) -> some View {
        let title = [page.title, role, "shortcut"].compactMap { $0 }.joined(separator: " ")
        return ShortcutField(
            shortcut: key, monitor: model.keyMonitor, refuse: model.refusal(for: action),
            quick: .init(action: action, title: title, options: { editing = true })
        )
        .font(empty ? Look.rowTitle : Look.label)
        .foregroundStyle(Look.ink)
        .disabled(model.shortcutEditorBusy)
    }
}
