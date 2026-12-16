import MorseDecide
import MorseModels
import MorseSpeech
import SwiftUI

/// Hidden until the computer-use agent uses it (W4 brings it back in Settings → Assistant).
/// Settings → Assistant: which model answers Morse's quick checks while it acts (is this
/// click risky, did that step work) when its own rules can't tell. OpenAI uses the OpenAI API
/// key saved under Providers, the same one cleanup and the assistant use; On this Mac runs
/// Perplexity's open Decider Flash, downloaded once.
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
                        ForEach(DecisionModel.allCases, id: \.self) { model in Text(model.name).tag(model) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            Text(note).settingsNote()
        }
    }

    private var download: String {
        model.library.failure == .decider
            ? model.detail(for: .decider) : "It’s a \(LocalAsset.decider.size) download."
    }

    private var note: String {
        switch choice {
        case .off:
            "Not used yet. When Morse acts and its own rules can’t tell whether a step is risky or worked, it will ask you."
        case .openAI:
            "Not used yet. When Morse acts and its own rules can’t tell whether a step is risky or worked, the question, the window’s picture and the step will go to OpenAI. A risk the rules flag always asks you."
        case .local:
            "Not used yet. When Morse acts and its own rules can’t tell whether a step is risky or worked, Perplexity’s open Decider Flash will answer on this Mac, and nothing will leave it. A risk the rules flag always asks you."
                + (model.ready(.decider) ? "" : " " + download)
        }
    }
}
