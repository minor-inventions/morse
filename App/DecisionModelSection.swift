import MorseDecide
import MorseModels
import MorseSpeech
import SwiftUI

/// Settings → Assistant, under the do-it key: which model answers Morse's quick checks while
/// it acts (is this click risky) when its own rules can't tell. OpenAI uses the OpenAI API key
/// saved under Providers, the same one cleanup and the assistant use; On this Mac runs
/// Perplexity's open Decider Flash, downloaded once, offered only on a Mac with the memory for it.
struct DecisionModelSection: View {
    let model: AppModel
    let open: (ProviderItem) -> Void
    @AppStorage(DecisionModel.key, store: AppDefaults.shared) private var choice = DecisionModel.off

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            LabeledContent("Decision model") {
                HStack(spacing: Look.Space.x8) {
                    if let provider = choice.provider {
                        let item = ProviderItem.api(provider)
                        Button(model.providers.hasKey(item) ? "Key saved" : "Add key") { open(item) }.settingsLink()
                    }
                    if choice == .local, !model.ready(.decider) {
                        DownloadControl(model: model, asset: .decider)
                    }
                    Picker("Decision model", selection: $choice) {
                        ForEach(DecisionModel.offered(picked: choice), id: \.self) { model in
                            Text(model.name).tag(model)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            Text(note).settingsNote()
        }
        .onChange(of: choice) { model.doing.settingsChanged() }
    }

    private var download: String {
        model.library.failure == .decider
            ? model.detail(for: .decider) : "It’s a \(LocalAsset.decider.size) download."
    }

    private var note: String {
        switch choice {
        case .off:
            "While Morse does something for you, a step its own rules flag, or can’t judge without a model (keys, a typed return), waits on a countdown."
        case .openAI:
            "While Morse does something for you and its own rules can’t tell whether a step could send, delete or pay, the step, what it acts on and the screen’s picture go to OpenAI. It can add a countdown, never take one away."
                + (model.providers.hasKey(.api(.openAI)) ? "" : " Until a key is saved, it works as None.")
        case .local:
            "While Morse does something for you and its own rules can’t tell whether a step could send, delete or pay, Perplexity’s open Decider Flash answers on this Mac, and nothing leaves it. It can add a countdown, never take one away."
                + (model.ready(.decider) ? "" : " " + download + " Until then, it works as None.")
        }
    }
}
