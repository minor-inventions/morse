import MorseShell
import SwiftUI

/// Only the visible part of an expandable step takes clicks while Morse works in another app.
struct TypingAreas: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}

struct ChatTypingStep<Content: View>: View {
    let id: Chat.StepID
    let full: String
    let live: Bool
    let model: PillPanel.Model
    @ViewBuilder let content: (String, Bool) -> Content
    @State private var available: CGFloat?
    var reading = ScaledType(Look.reading)
    var detail = ScaledType(Look.detailLabel)

    var body: some View {
        let typing = Chat.Typing(
            full: full, width: available ?? (live ? ChatCardGlass.textWidth : CardInset.chipTextWidth),
            font: live ? reading.native() : detail.native(), lines: live ? 2 : 1)
        let open = model.expansion.open == id
        Group {
            if typing.cut && model.canExpand {
                let toggle = { model.expansion.toggle(id) }
                Button(action: toggle) {
                    content(open ? full : typing.preview, open)
                        .multilineTextAlignment(.leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .onHover { inside in
                    if inside { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
                }
                .accessibilityLabel(Text(verbatim: full))
                .accessibilityAction(named: Text(open ? "Collapse" : "Expand"), toggle)
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: TypingAreas.self, value: [geometry.frame(in: .named("chatViewport"))])
                    }
                }
            } else {
                content(typing.preview, false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: full))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { if $0 > 0 { available = $0 } }
    }
}
