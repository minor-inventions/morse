import MorseModels
import MorseSpeech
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
            ProviderModelMenu(model: model, items: items) {
                HStack(spacing: Look.Space.x8) {
                    Text("Assistant").fixedSize()
                    Spacer(minLength: 0)
                    Text(value).lineLimit(1).truncationMode(.middle).foregroundStyle(Look.quiet)
                    Image(systemName: "chevron.right").font(Look.caption).foregroundStyle(Look.quiet)
                }
                .padding(.horizontal, Look.Row.inset).frame(height: Look.Row.compact)
                .background(
                    hovering && !model.switchingBusy ? Look.hover : .clear, in: .rect(cornerRadius: Look.Radius.sm)
                )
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
