import MorseCore
import MorseModels
import MorseShell
import SwiftUI

/// Settings → Assistant: the model Do it plans with, and how it acts. Off until picked.
struct AssistantSettingsView: View {
    let model: AppModel
    @Bindable var settings: AssistantSettings

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            if !settings.isOn, settings.cloud == .claudeCLI || settings.cutBrain == "Claude Code" {
                if settings.claudeCodePath != nil {
                    note("To use Claude Code, load its models and confirm your choice after each restart.")
                } else {
                    note(
                        "Claude Code is unavailable in this copy. Choose another assistant."
                    )
                }
            } else if let cut = settings.cutBrain {
                note("\(cut) is no longer supported — continue with ChatGPT.")
            }
            SearchSwitch(model: model, showLink: true)
            Hairline()
            ComputerUseSection(model: model)
            if settings.supportsLive {
                LiveSection(model: model, settings: settings)
            } else {
                note("Claude Code handles one request at a time. Choose another assistant to use Live Mode.")
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).settingsNote()
    }
}

/// Shared by the active model and the uncommitted model review.
struct EffortPicker: View {
    let choice: ModelSelection
    @Binding var effort: ThinkingEffort?

    var body: some View {
        if !choice.supportedEfforts.isEmpty {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                HStack {
                    Text("Thinking effort").font(Look.rowTitle)
                    Spacer(minLength: Look.Space.x8)
                    PaperPicker(
                        title: "Thinking effort",
                        rows: [.choice(id: "default", name: "Default")]
                            + choice.supportedEfforts.map {
                                .choice(id: $0.rawValue, name: $0.title)
                            },
                        current: effort?.rawValue ?? "default", edge: .trailing
                    ) { pick in
                        if case .choice(let id) = pick { effort = ThinkingEffort(rawValue: id) }
                    } label: { open in
                        PaperTrigger(open: open) {
                            HStack(spacing: Look.Space.x6) {
                                Text(effort?.title ?? "Default").font(Look.bodyMedium)
                                Image(systemName: "chevron.down").font(Look.caption)
                            }
                        }
                    }
                    .accessibilityLabel("Thinking effort")
                    .accessibilityValue(effort?.title ?? "Default")
                }
                Text("Higher effort can take longer and use more credits. Applies to the next request.")
                    .settingsNote()
            }
        }
    }
}

private struct LiveSection: View {
    let model: AppModel
    @Bindable var settings: AssistantSettings

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            SwitchRow("Live Mode", isOn: $settings.liveEnabled)
            Text(
                "When enabled, pressing the Assistant shortcut starts Live. Your microphone audio and main display stay shared with the Live provider after you release the keys."
            )
            .settingsNote()
            if settings.liveEnabled {
                let live = settings.liveModel
                let item = ProviderItem.api(live.provider)
                LabeledContent("Live model") {
                    Button(model.providers.canUse(live.provider) ? "Key saved" : "Add API key") {
                        MainWindow.settings.push(.connection(item))
                    }.settingsLink()
                    Picker("Live model", selection: $settings.liveModel) {
                        ForEach(LiveModel.allCases, id: \.self) { Text($0.name).tag($0) }
                    }.labelsHidden().fixedSize()
                }
                Text(
                    "\(live.provider.name) bills your API key at about \(live.price), plus reasoning and Assistant usage. Your ChatGPT plan doesn’t cover Live."
                )
                .settingsNote()
                if live == .google, let note = live.provider.note { Text(note).settingsNote() }
                LabeledContent("Disconnect after silence") {
                    Picker("Disconnect after silence", selection: $settings.liveIdle) {
                        ForEach(LiveIdle.allCases, id: \.self) { Text($0.label).tag($0) }
                    }.labelsHidden().fixedSize()
                }
                Text(
                    "Press the shortcut again or click End Live to stop sharing. Computer requests go to your Assistant model and results return to the Live provider."
                )
                .settingsNote()
            }
        }
    }
}
