import MorseCore
import MorseInsert
import SwiftUI

/// A throwaway draft for one selected row. Editing never writes back into history.
struct BriefPreview: View {
    let entry: RecentDictations.Entry
    let review: (String) -> Void
    let close: () -> Void
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Coding brief")
                    .font(Look.section)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text("Edits aren’t saved.")
                    .font(Look.callout)
                    .foregroundStyle(Look.quiet)
            }
            TextEditor(text: $text)
                .font(Look.reading)
                .lineSpacing(Look.readingLeading)
                .scrollContentBackground(.hidden)
                .autocorrectionDisabled()
                .focused($editing)
                .accessibilityLabel("Coding brief")
                // Eight lines in a typical window. Keep the title and both actions on short screens.
                .containerRelativeFrame(.vertical) { height, _ in min(192, max(60, height - 116)) }
                .padding(.vertical, 12)
                .padding(.horizontal, 8)
                .background(Look.paper, in: .rect(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Look.rule).allowsHitTesting(false)
                }
            AssistantGlassGroup {
                HStack(spacing: 8) {
                    Spacer()
                    Button("Close", action: close)
                    Button("Review task…") { review(text) }
                        .disabled(text.allSatisfy(\.isWhitespace))
                    Button("Copy Brief") { Inserter.copy(text) }
                        .reviewButton(prominent: true)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(text.allSatisfy(\.isWhitespace))
                }
                .reviewButton()
            }
            .tint(.primary)
        }
        .padding(12)
        .background(Look.paper2, in: .rect(cornerRadius: 12))
        .onAppear {
            text = CodingBrief.draft(for: entry) ?? ""
            editing = true
        }
        .onExitCommand(perform: close)
    }
}
