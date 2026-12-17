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
    var reading = ScaledType(Look.reading)
    var detail = ScaledType(Look.detailLabel)

    var body: some View {
        // A chip has two 8 pt insets and a 16 pt checkmark with a 4 pt gap.
        let inset = 2 * Look.Space.x8 + Look.Space.x16 + Look.Space.x4
        let typing = Chat.Typing(
            full: full, width: ChatCardGlass.textWidth - (live ? 0 : inset),
            font: live ? reading.native() : detail.native(), lines: live ? 2 : 1)
        let open = model.expansion.open == id
        if typing.cut && model.canExpand {
            let toggle = { model.expansion.toggle(id, typing: typing) }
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
                    Color.clear.preference(key: TypingAreas.self, value: [geometry.frame(in: .named("chatViewport"))])
                }
            }
        } else {
            content(typing.preview, false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: full))
        }
    }
}
