import MorseDecide
import MorseModels
import SwiftUI

/// Safety checks have their own explicit selection, independent of the planner.
struct DecisionModelSection: View {
    let model: AppModel
    let open: (ProviderItem) -> Void
    @AppStorage(DecisionModel.key, store: AppDefaults.shared) private var choice = DecisionModel.off

    @AppStorage(DecisionModel.routerKey, store: AppDefaults.shared) private var routerModel = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            LabeledContent("Decision model") {
                HStack(spacing: Look.Space.x8) {
                    if let provider = choice.provider {
                        let item = ProviderItem.api(provider)
                        Button(model.providers.hasKey(item) ? "Key saved" : "Add key") { open(item) }.settingsLink()
                    }
                    Picker("Decision model", selection: $choice) {
                        ForEach(DecisionModel.allCases, id: \.self) { model in
                            Text(model.name).tag(model)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            Text(note).settingsNote()
            if let provider = choice.provider, provider.catalog == .openRouter, model.providers.canUse(provider) {
                CatalogPicker(
                    settings: model.providers, source: .api(provider), operation: .decisions, model: $routerModel)
            }
        }
        .onChange(of: routerModel) { model.doing.settingsChanged() }
        .onChange(of: choice) { model.doing.settingsChanged() }
    }

    private var note: String {
        guard let provider = choice.provider else {
            return "A step Morse’s rules flag or can’t judge without a model waits on a countdown."
        }
        var text =
            "When Morse’s rules can’t tell whether a step could send, delete or pay, the step, its target and a picture of the screen go to "
            + provider.name + ". The model can add a countdown, never take one away."
        if let note = provider.note { text += " " + note }
        if !model.providers.hasKey(.api(provider)) {
            text += " Without a key, configured checks wait on a countdown."
        } else if provider.catalog == .openRouter && routerModel.isEmpty {
            text += " Load models and pick one to enable checks. Usage is billed to your key."
        }
        return text
    }
}
