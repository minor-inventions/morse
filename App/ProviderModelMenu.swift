import MorseModels
import SwiftUI

struct ProviderModelMenu<Content: View>: View {
    let model: AppModel
    let task: ProviderTask
    let items: [ProviderItem]
    let open: ((ProviderItem?) -> Void)?
    @ViewBuilder let content: Content
    @State private var review: SelectionReview?
    @State private var editor: ProviderItem?
    @State private var pendingDraft: ProviderChoice?
    @State private var failed = false

    private var settings: ProviderSettings { model.providers }
    private var current: ProviderChoice { settings.current(task) }

    var body: some View {
        Menu {
            if task == .assistant && model.assistant.isOn {
                Text("Switching ends the current conversation")
            }
            ForEach(items, id: \.self) { item in
                group(item)
            }
            if let open {
                Divider()
                if task != .voice { option(.off(task), label: "Off") }
                Button("Add connection…", systemImage: "plus") { open(nil) }
            }
        } label: {
            content
        }
        .disabled(open == nil && model.switchingBusy)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize(horizontal: false, vertical: true)
        .alert(
            review?.title ?? "",
            isPresented: Binding(
                get: { review != nil }, set: { if !$0 { review = nil } }
            ), presenting: review
        ) { proposed in
            Button("Use for " + task.rawValue) { commit(proposed) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text($0.message)
        }
        .alert("This choice changed", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Check the connection in Providers and choose again.")
        }
        .sheet(
            isPresented: Binding(get: { editor != nil }, set: { if !$0 { editor = nil } }),
            onDismiss: {
                // AppKit can present a review only after the editor has left the window.
                if let pendingDraft {
                    self.pendingDraft = nil
                    propose(pendingDraft)
                }
            }
        ) {
            if let editor {
                AssistantModelField(settings: settings, task: task, item: editor) { draft in
                    pendingDraft = draft
                    self.editor = nil
                }
            }
        }
    }

    @ViewBuilder private func group(_ item: ProviderItem) -> some View {
        let choices = settings.options(item, for: task)
        Section {
            if let first = choices.first, case .assistant(let choice) = first {
                Text(model.access(for: choice))
            }
            ForEach(choices, id: \.id) { choice in
                option(choice, label: settings.label(choice))
            }
            if let open {
                if case .api(let provider) = item {
                    if settings.canUse(provider) && (task == .assistant || provider.api == .openAIChat) {
                        Button("Enter model ID…") { editor = item }
                    }
                    if !settings.canUse(provider) || provider.editableAddress {
                        Button("Configure \(item.name)…") { open(item) }
                    }
                } else if item == .local && task == .assistant {
                    Button("Server and model…") { editor = item }
                } else if item == .fish {
                    Button("Choose voice…") { editor = item }
                } else if item != .local {
                    Button(choices.isEmpty ? "Choose a model…" : "Refresh models…") { open(item) }
                }
            }
        } header: {
            Label {
                Text(settings.title(item))
            } icon: {
                item.icon
            }
        }
    }

    private func option(_ choice: ProviderChoice, label: String) -> some View {
        Button {
            propose(choice)
        } label: {
            if current == choice { Label(label, systemImage: "checkmark") } else { Text(label) }
        }
    }

    private func propose(_ choice: ProviderChoice) {
        guard choice != current || (task == .assistant && model.assistant.brain != .off && !model.assistant.isOn)
        else { return }
        if open == nil && model.switchingBusy { return }
        let proposed = SelectionReview(choice, model: model)
        if proposed.message.isEmpty { commit(proposed) } else { review = proposed }
    }

    private func commit(_ proposed: SelectionReview) {
        guard SelectionReview(proposed.choice, model: model) == proposed else {
            failed = true
            return
        }
        if open == nil {
            guard case .assistant(let choice) = proposed.choice, !model.switchingBusy else { return }
            guard settings.quickSwitch(choice, revision: proposed.revision, busy: model.switchingBusy) else {
                failed = true
                return
            }
        } else if !model.apply(proposed.choice) {
            failed = true
            return
        }
        AccessibilityNotification.Announcement(
            "\(task.rawValue), \(settings.title(proposed.choice.item)), \(settings.label(proposed.choice))"
        ).post()
    }
}
