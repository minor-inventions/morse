import MorseModels
import MorseSpeech
import SwiftUI

/// Credentials belong in the same Keychain as Settings. The selection is only a draft.
struct SetupProviders: View {
    let model: AppModel
    let select: (ProviderChoice) -> Void
    let skip: () -> Void
    @State private var item: ProviderItem?
    @State private var api = false
    @State private var key = ""
    @State private var failure: String?
    @State private var welcome = false
    @AppStorage("chatGPTPlanExplained", store: AppDefaults.shared) private var explained = false
    private var settings: ProviderSettings { model.providers }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if item != nil || api {
                Button {
                    if item == nil { api = false }
                    item = nil
                    failure = nil
                    key = ""
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }.buttonStyle(.plain)
            }
            if let item {
                Text(settings.title(item)).font(Look.pageTitle)
                connection(item).id(item)
            } else if api {
                ForEach(CleanupProvider.all.filter { !$0.editableAddress }, id: \.id) { provider in
                    option(.api(provider), provider.name)
                }
            } else {
                option(.onDevice, "On this Mac")
                ForEach(model.assistant.chatGPTIDs, id: \.self) { id in
                    option(.chatGPT(id), settings.title(.chatGPT(id)))
                }
                option(.chatGPT(nil), "Continue with ChatGPT")
                Button("Use an API key for polishing") { api = true }.buttonStyle(.plain)
            }
            if let failure { Text(failure).font(Look.reading).foregroundStyle(Look.windowHint) }
            Hairline()
            Button("Skip polishing", action: skip).buttonStyle(.plain)
        }
        .font(Look.readingMedium)
        .task { await model.library.refresh() }
        .alert("You’re using your ChatGPT plan", isPresented: $welcome) {
            Button("Got it") { explained = true }
        } message: {
            Text("Eligible usage in this app uses your ChatGPT plan. Manage usage in your ChatGPT settings.")
        }
    }

    private func option(_ source: ProviderItem, _ name: String) -> some View {
        Button {
            item = source
        } label: {
            HStack {
                ProviderMark(item: source)
                Text(name)
                Spacer()
                Image(systemName: "chevron.right")
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func connection(_ source: ProviderItem) -> some View {
        if case .chatGPT = source {
            ChatGPTAccountField(model: model, item: source) { newItem in
                item = newItem
                welcome = !explained
            }
        }
        if case .api(let provider) = source, !settings.canUse(provider) {
            if settings.hasKey(source) {
                Text("Update the saved key in Settings → Accounts & API keys.").font(Look.body)
            } else {
                Text(
                    "Polishing sends text only. Morse saves your key in Keychain. Your provider may charge for usage."
                ).font(Look.body)
                SecureField("API key", text: $key)
                Button("Save key") {
                    do {
                        try settings.saveKey(key, for: source)
                        key = ""
                        failure = nil
                    } catch {
                        failure = "Couldn’t save the key. Try again."
                    }
                }.morseButton(primary: true).disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } else {
            let choices = settings.options(source, for: .cleanup)
            ForEach(choices, id: \.id) { choice in
                if let asset = choice.asset, !model.ready(asset) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(settings.label(choice))
                            Text(model.detail(for: asset)).font(Look.body)
                        }
                        Spacer()
                        DownloadControl(model: model, asset: asset)
                    }
                } else {
                    Button(settings.label(choice)) { select(choice) }.morseButton()
                }
            }
            if case .api(let provider) = source, provider.api == .openAIChat, choices.isEmpty {
                AssistantModelField(settings: settings, task: .cleanup, item: source, previous: nil, submit: select)
            }
        }
    }
}
