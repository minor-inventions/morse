import MorseCore
import MorseInsert
import SwiftUI

/// A throwaway draft for one selected row. Editing never writes back into history.
struct BriefPreview: View {
    let entry: RecentDictations.Entry
    let close: () -> Void
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Look.rowGap) {
            Text("Coding brief")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            TextEditor(text: $text)
                .font(Look.reading)
                .lineSpacing(Look.readingLeading)
                .scrollContentBackground(.hidden)
                .autocorrectionDisabled()
                .focused($editing)
                .accessibilityLabel("Coding brief")
                .frame(height: 180)
                .padding(8)
                .background(Look.paper2, in: .rect(cornerRadius: 6))
            HStack {
                Text("Edits aren’t saved.")
                    .foregroundStyle(Look.quiet)
                Spacer()
                Button("Close", action: close)
                Button("Copy Brief") { Inserter.copy(text) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(text.allSatisfy(\.isWhitespace))
            }
        }
        .padding(.horizontal, 16)
        .onAppear {
            text = CodingBrief.draft(for: entry) ?? ""
            editing = true
        }
        .onExitCommand(perform: close)
    }
}
