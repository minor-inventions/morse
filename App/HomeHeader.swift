import MorseKeys
import SwiftUI

/// Both features keep their shortcut when off. The title row and key stay in place
/// while the content below them scrolls.
struct FeatureHeader<Controls: View>: View {
    @Bindable var model: AppModel
    let page: MainView.Page
    @Binding var enabled: Bool
    let inset: CGFloat
    let empty: Bool
    @ViewBuilder let controls: Controls
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageBar(title: page.title, compact: inset == Look.formMargin) {
                NativeSwitch(title: "Enable " + page.title, isOn: $enabled)
                    .fixedSize()
                    .help((enabled ? "Turn off " : "Turn on ") + page.title)
                Spacer(minLength: 0)
                controls
            }
            shortcut.padding(.bottom, Look.Space.x16)
        }
        .frame(maxWidth: Look.pageWidth, alignment: .leading)
        .padding(.horizontal, inset)
    }

    private var shortcut: some View {
        @Bindable var doing = model.doing
        let keys = $model.keys
        let assistant = page == .assistant
        return HStack(alignment: .firstTextBaseline, spacing: Look.Space.x6) {
            if AppDefaults.launch == .companion {
                Text(AppDefaults.companionStatus)
            } else if !assistant && keys.wrappedValue.separate {
                if !enabled { Text("Off ·") }
                Text("Hold")
                cap(keys.hold, role: "hold")
                Text("Tap")
                cap(keys.tap, role: "tap")
            } else {
                if !enabled { Text("Off ·") }
                let key = assistant ? $doing.shortcut : keys.one
                let conflict = assistant && enabled && key.wrappedValue != nil && doing.keyLabel.isEmpty
                let hint = enabled && key.wrappedValue != nil && !conflict
                let live = assistant && model.assistant.liveEnabled
                if hint { Text(live ? "Press" : "Hold") }
                cap(key)
                if conflict { Text("Shortcut unavailable") }
                if hint {
                    if live {
                        Text(doing.call == nil ? "to start Live" : "to end Live")
                    } else {
                        Text(assistant ? "to talk to Morse" : "to dictate")
                    }
                }
            }
        }
        .font(empty ? Look.reading : Look.body)
        .foregroundStyle(empty && enabled ? Look.ink : Look.windowHint)
        .overlayPreferenceValue(ShortcutNote.self, alignment: .topLeading) { note in
            note?.label.fixedSize().offset(y: Look.Space.x24 + Look.Space.x4).allowsHitTesting(false)
        }
        .popover(isPresented: $editing, arrowEdge: .bottom) {
            ShortcutEditor(model: model, action: .dictate, title: page.title)
        }
    }

    private func cap(_ key: Binding<Shortcut?>, role: String? = nil) -> some View {
        let title = [page.title, role, "shortcut"].compactMap { $0 }.joined(separator: " ")
        let assistant = page == .assistant
        let refuse: (Shortcut) -> String? = assistant ? model.doing.refused : model.refusal(for: .dictate)
        let current = key.wrappedValue
        let choices =
            assistant
            ? Shortcut.assistantSuggestions(except: current) { refuse($0) == nil }
            : Action.dictate.suggestions(except: current) { refuse($0) == nil }
        return ShortcutField(
            shortcut: key, monitor: model.keyMonitor, refuse: refuse,
            quick: .init(title: title, presets: choices, options: assistant ? nil : { editing = true })
        )
        .font(empty ? Look.rowTitle : Look.label)
        .foregroundStyle(Look.ink)
        .disabled(model.shortcutEditorBusy)
    }
}
