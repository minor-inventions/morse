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
                if model.providers.offersClaudeSetup {
                    note("Choose Claude to check your connection and resume Assistant.")
                } else {
                    note(
                        "Claude Code is unavailable in this copy. Choose another assistant."
                    )
                }
            } else if let cut = settings.cutBrain {
                note("\(cut) is no longer supported — continue with ChatGPT.")
            }
            SettingsRow {
                MainWindow.settings.push(.macAccess)
            } label: {
                Text("Mac access").font(Look.rowTitle)
                Spacer()
                Text("Search and control").foregroundStyle(Look.windowHint)
            }
            SettingsRow {
                MainWindow.settings.push(.memory)
            } label: {
                Text("Memory").font(Look.rowTitle)
                Spacer()
                Text(model.remembers ? "On" : "Off").foregroundStyle(Look.windowHint)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).settingsNote()
    }
}

struct AssistantAccessSettings: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            SearchSwitch(model: model, showLink: true)
            Hairline()
            ComputerUseSection(model: model)
        }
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
