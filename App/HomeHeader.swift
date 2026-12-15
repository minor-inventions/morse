import MorseKeys
import MorseModels
import MorseSpeech
import SwiftUI

/// Switches never erase shortcuts. Turning on an unconfigured Assistant starts
/// model selection, with the same account and access review used by Settings.
struct FeatureSwitch: View {
    @Bindable var model: AppModel
    let page: MainView.Page
    let openAssistant: (() -> Void)?

    var body: some View {
        NativeSwitch(title: "Enable " + page.title, isOn: page == .home ? $model.dictationEnabled : assistant)
            .fixedSize()
            .help((enabled ? "Turn off " : "Turn on ") + page.title)
    }

    private var enabled: Bool {
        page == .home ? model.dictationEnabled : model.assistant.isOn
    }

    private var assistant: Binding<Bool> {
        Binding(get: { model.assistant.isOn }) { on in
            guard on else { return model.assistant.pause() }
            guard let choice = model.assistant.pausedSelection, model.providers.canUse(choice) else {
                openAssistant?()
                return
            }
            // A download or an open microphone deserves a fresh confirmation.
            if (model.wakeTesting && model.wakeWord) || !model.ready(.voice(model.assistant.localVoice)) {
                openAssistant?()
                MainWindow.settings.push(.review(.assistant(choice)))
            } else if !model.providers.select(choice) {
                openAssistant?()
            }
        }
    }
}

/// Only the keycap is interactive. Its face records a shortcut, and its
/// chevron offers suggestions or the full editor for separate keys.
struct HomeHeader: View {
    @Bindable var model: AppModel
    let page: MainView.Page
    let empty: Bool
    @State private var editing = false

    private var dictation: Bool { page == .home }
    private var action: Action { dictation ? .dictate : .ask }

    var body: some View {
        let active = model.listeningKeys.enabled(action)
        let keys = dictation ? $model.keys : $model.askKeys
        HStack(alignment: .firstTextBaseline, spacing: Look.Space.x6) {
            if !active { Text("Off ·") }
            if keys.wrappedValue.separate {
                Text("Hold")
                cap(keys.hold, role: "hold")
                Text("Tap")
                cap(keys.tap, role: "tap")
            } else {
                let hint = active && keys.wrappedValue.one != nil
                if hint { Text(dictation ? "Hold" : "Tap") }
                cap(keys.one)
                if hint { Text(dictation ? "to dictate" : "to ask") }
            }
        }
        .font(empty ? Look.reading : Look.body)
        .foregroundStyle(empty && active ? Look.ink : Look.windowHint)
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

    static func use(_ keys: KeyBindings, tapFirst: Bool = false) -> (verb: String, key: String)? {
        let hold = keys.holdKey.map { ("Hold", $0.label) }
        let tap = keys.tapKey.map { ("Tap", $0.label) }
        return tapFirst ? tap ?? hold : hold ?? tap
    }
}
