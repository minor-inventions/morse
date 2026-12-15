import MorseModels
import MorseSpeech
import SwiftUI

/// A quick switch for configured assistants only. Setup and defaults live in the main window.
struct ProviderModelMenu<Content: View>: View {
    let model: AppModel
    let items: [ProviderItem]
    @ViewBuilder let content: Content
    @State private var review: SelectionReview?
    @State private var failed = false
    private var settings: ProviderSettings { model.providers }

    var body: some View {
        Menu {
            Text("Switching ends the current conversation")
            ForEach(items, id: \.self) { item in
                Section(settings.title(item)) {
                    ForEach(settings.options(item, for: .assistant), id: \.id) { choice in
                        Button {
                            guard choice != model.current(.assistant), !model.switchingBusy else { return }
                            let proposal = SelectionReview(choice, model: model)
                            if proposal.message.isEmpty { commit(proposal) } else { review = proposal }
                        } label: {
                            if choice == model.current(.assistant) {
                                Label(settings.label(choice), systemImage: "checkmark")
                            } else {
                                Text(settings.label(choice))
                            }
                        }
                    }
                }
            }
        } label: {
            content
        }
        .disabled(model.switchingBusy)
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize(horizontal: false, vertical: true)
        .alert(
            review?.title ?? "",
            isPresented: Binding(
                get: { review != nil }, set: { if !$0 { review = nil } }
            ), presenting: review
        ) { proposed in
            Button("Use for Assistant") { commit(proposed) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text($0.message)
        }
        .alert("This choice changed", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Check the provider in Settings and choose again.")
        }
    }

    private func commit(_ proposed: SelectionReview) {
        guard SelectionReview(proposed.choice, model: model) == proposed,
            case .assistant(let choice) = proposed.choice,
            settings.quickSwitch(choice, revision: proposed.revision, busy: model.switchingBusy)
        else {
            failed = true
            return
        }
        AccessibilityNotification.Announcement(
            "Assistant, \(settings.title(proposed.choice.item)), \(settings.label(proposed.choice))"
        ).post()
    }
}
