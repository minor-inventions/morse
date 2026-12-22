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
