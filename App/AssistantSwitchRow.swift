import MorseModels
import SwiftUI

extension AppModel {
    var switchingBusy: Bool {
        switch phase {
        case .idle, .problem: !takes.isEmpty || speaker != nil
        case .loading, .listening, .working, .looking, .answering: true
        }
    }
}

struct AssistantSwitchRow: View {
    let model: AppModel
    @State private var hovering = false

    var body: some View {
        let settings = model.providers
        let items = settings.quickItems
        if !items.isEmpty, let choice = model.assistant.selection {
            let item = choice.connection.item
            let value = settings.title(item) + " · " + settings.label(.assistant(choice))
            ProviderModelMenu(model: model, task: .assistant, items: items, open: nil) {
                HStack(spacing: 7) {
                    Text("Assistant").fixedSize()
                    Spacer(minLength: 0)
                    ProviderMark(item: item, size: 17)
                    Text(value).lineLimit(1).truncationMode(.middle).foregroundStyle(Look.quiet)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Look.quiet)
                }
                .padding(.horizontal, 9).frame(height: 28)
                .background(hovering && !model.switchingBusy ? Look.hover : .clear, in: .rect(cornerRadius: 6))
                .contentShape(.rect)
            }
            .onHover { hovering = $0 }
            .help(value)
            .accessibilityLabel("Switch assistant")
            .accessibilityValue(value)
            Hairline().padding(.vertical, 6)
        }
    }
}
