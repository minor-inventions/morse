import MorseModels
import MorseSpeech
import SwiftUI

/// A way into the floating chat even when Dictation's idle pill is hidden.
struct AssistantPage: View {
    let model: AppModel
    let settings: () -> Void

    var body: some View {
        GeometryReader { space in
            let inset = Look.inset(for: space.size.width)
            VStack(alignment: .leading, spacing: 0) {
                FeatureHeader(model: model, page: .assistant, enabled: enabled, inset: inset, empty: true) {
                    modelButton(compact: inset == Look.formMargin)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: Look.Space.x24) {
                        start
                        VStack(alignment: .leading, spacing: Look.Space.x8) {
                            Text("Try asking").font(Look.section).accessibilityAddTraits(.isHeader)
                            Text("“Open Calculator.”")
                            Text("“How do I share this window?”")
                        }
                    }
                    .padding(.top, Look.Space.x8)
                    .padding(.bottom, Look.Space.x32)
                    .modifier(PageColumn(inset: inset))
                }
            }
            .foregroundStyle(Look.ink)
        }
        .toolbar { ToolbarSteady() }
    }

    private var enabled: Binding<Bool> {
        Binding(get: { model.assistant.isOn }) { on in
            if on { turnOn() } else { model.assistant.pause() }
        }
    }

    private func turnOn() {
        guard let saved = model.assistant.pausedSelection, model.providers.canUse(saved) else { return settings() }
        // A voice download still needs the review used for a new model.
        if !model.ready(.voice(model.assistant.localVoice)) {
            settings()
            MainWindow.settings.push(.review(.assistant(saved)))
        } else if !model.providers.select(saved) {
            settings()
        }
    }

    private func modelButton(compact: Bool) -> some View {
        let choice = model.assistant.selection ?? model.assistant.pausedSelection
        let name = choice.map { model.providers.label(.assistant($0)) } ?? "Choose model"
        return Button(action: settings) {
            PaperTrigger(open: false) {
                HStack(spacing: Look.Space.x6) {
                    if !compact {
                        if let item = choice?.connection.item { ProviderMark(item: item, size: Look.Space.x16) }
                        Text(name).font(Look.bodyMedium).lineLimit(1).truncationMode(.middle)
                    }
                    Image(systemName: "gearshape")
                }
            }
        }
        .buttonStyle(.plain)
        .help("Assistant settings")
        .accessibilityLabel("Assistant settings")
        .accessibilityValue(name)
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            Text("Ask Morse to do something on your Mac or show you how.").font(Look.reading)
            if let problem = model.providers.problem(for: .assistant) {
                Text(problem).settingsNote()
                Button("Review Assistant Settings…", action: settings).morseButton(primary: true)
            } else if model.assistant.isOn {
                Button("Open Chat") { model.openChat() }
                    .morseButton(primary: true)
                    .disabled(!model.canOpenChat)
            } else if model.assistant.pausedSelection == nil {
                Text("Choose a model from your ChatGPT plan, OpenAI or Anthropic to turn on Assistant.")
                    .settingsNote()
                Button("Set Up Assistant…", action: settings).morseButton(primary: true)
            }
        }
    }
}
