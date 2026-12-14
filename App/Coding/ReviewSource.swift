import AppKit
import MorseCore
import SwiftUI

struct ReviewSource: View {
    let review: CodingReview

    var body: some View {
        if let file = review.files.first(where: { $0.file == review.selected }) ?? review.source {
            let editing = file.file == review.source?.file
            let contents = editing && review.applied ? review.proposal?.updated ?? file.contents : file.contents
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    PageTitle(title: file.path).help(file.path)
                    Spacer()
                    if let line = review.highlightedLine {
                        Text("Line \(line)").monospacedDigit().foregroundStyle(Look.quiet)
                    }
                }
                Text(editing ? "Only this file can change." : "Read-only context")
                    .foregroundStyle(Look.quiet)
                SourceText(text: contents, line: review.highlightedLine)
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Look.rule) }
            }
        } else {
            ContentUnavailableView(
                "No source selected", systemImage: "doc.text",
                description: Text(
                    "Choose the file you want \(review.provider.name) to edit. You can inspect it here before sending.")
            )
        }
    }
}

/// A local, read-only source viewer. Diagnostic paths never launch an external
/// app or read a new file. Only the selected source snapshot can appear here.
private struct SourceText: NSViewRepresentable {
    let text: String
    let line: Int?

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        view.textContainerInset = NSSize(width: 10, height: 12)
        view.textColor = .textColor
        view.setAccessibilityLabel("Selected source file")
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        if !view.string.utf8.elementsEqual(text.utf8) { view.string = text }
        guard let manager = view.layoutManager else { return }
        let value = text as NSString
        let all = NSRange(location: 0, length: value.length)
        manager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
        guard let line, line > 0 else { return }
        var start = 0
        for _ in 1..<line {
            guard start < value.length else { return }
            start = NSMaxRange(value.lineRange(for: NSRange(location: start, length: 0)))
        }
        guard start < value.length else { return }
        let range = value.lineRange(for: NSRange(location: start, length: 0))
        manager.addTemporaryAttribute(
            .backgroundColor, value: NSColor.systemOrange.withAlphaComponent(0.25), forCharacterRange: range)
        view.scrollRangeToVisible(range)
    }
}

struct ReviewChanges: View {
    let review: CodingReview

    var body: some View {
        if let proposal = review.proposal {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    PageTitle(title: review.applied ? "Applied to \(proposal.source.path)" : "Proposed changes")
                    Text(verbatim: proposal.summary).font(Look.reading).textSelection(.enabled)
                    Text(review.applied ? "Check the result in your project." : "The file on disk is unchanged.")
                        .foregroundStyle(Look.quiet)
                    ForEach(Array(proposal.edits.enumerated()), id: \.offset) { _, edit in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(proposal.source.file.lastPathComponent).font(.headline)
                                Spacer()
                                if !review.applied {
                                    Button("Line \(edit.line)") { review.show(proposal.source, line: edit.line) }
                                        .buttonStyle(.link)
                                }
                            }
                            code(edit.before, removed: true)
                            code(edit.after, removed: false)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ContentUnavailableView(
                "No proposed edits", systemImage: "text.badge.checkmark",
                description: Text("Send a reviewed brief to see each change before applying it."))
        }
    }

    private func code(_ text: String, removed: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: removed ? "minus" : "plus")
                .accessibilityLabel(removed ? "Remove" : "Insert")
            Text(verbatim: text.isEmpty ? "∅" : text)
                .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((removed ? Color.red : .green).opacity(0.1), in: .rect(cornerRadius: 6))
    }
}
