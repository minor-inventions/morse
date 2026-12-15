import MorseCore
import SwiftUI

extension RecentDictations.Entry {
    var copyLabel: String {
        if answer == nil { return "Copy dictation" }
        return hasCopyableAnswer ? "Copy answer" : "Copy question"
    }
}

/// One dictation: when, what you said, and where it went.
struct HistoryRow: View {
    let entry: RecentDictations.Entry
    let selected: Bool
    let keyboardFocus: Bool
    let copied: Bool
    let copy: () -> Void
    let copyQuestion: () -> Void
    let makeBrief: () -> Void

    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            if let answer = entry.answer {
                transcript(entry.text, style: Look.readingMedium)
                transcript(answer)
            } else {
                transcript(entry.text)
            }
            meta
        }
        .padding(.horizontal, Look.Space.x12)
        .padding(.vertical, Look.Row.inset)
        .background(selected ? Look.selected : hovered ? Look.hover : .clear, in: .rect(cornerRadius: Look.Radius.sm))
        .overlay {
            if selected && contrast == .increased {
                RoundedRectangle(cornerRadius: Look.Radius.sm)
                    .strokeBorder(Look.quiet, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, -Look.Space.x12)
        .contentShape(.rect)
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityActions {
            Button(entry.copyLabel, action: copy)
            if entry.hasCopyableAnswer { Button("Copy question", action: copyQuestion) }
            if selected { Button(entry.answer == nil ? "Make Brief…" : "Review coding task…", action: makeBrief) }
        }
    }

    /// Where it went, and what you can do with it.
    private var meta: some View {
        HStack(spacing: Look.Space.x6) {
            if let icon = AppIcon.image(entry.bundleID) {
                Image(nsImage: icon).resizable().frame(width: Look.Space.x16, height: Look.Space.x16)
                    .accessibilityHidden(true)
            }
            Text(entry.app.isEmpty ? "Unknown app" : entry.app)
                .font(Look.detailLabel)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("·").accessibilityHidden(true)
            Text(entry.date, format: .dateTime.hour().minute())
                .font(Look.callout, tabular: true).fixedSize()
            Spacer(minLength: 0)
            if selected {
                if entry.answer == nil {
                    Button(action: makeBrief) { actionLabel("Make Brief…", symbol: "square.and.pencil") }
                        .help("Make Brief…")
                } else {
                    Button(action: makeBrief) { actionLabel("Review coding task…", symbol: "checklist") }
                        .help("Review coding task…")
                }
            }
            Button(action: copy) {
                actionLabel(copied ? "Copied" : entry.copyLabel, symbol: copied ? "checkmark" : "doc.on.doc")
            }
            .help(entry.copyLabel + " (⌘C)")
            .keyboardShortcut(selected && keyboardFocus ? KeyboardShortcut("c", modifiers: .command) : nil)
            .opacity(selected || hovered || copied ? 1 : 0)
            .disabled(!selected && !hovered)
            .accessibilityHidden(!selected)
        }
        .buttonStyle(.borderless)
        .tint(Look.windowHint)
        .font(Look.callout)
        .foregroundStyle(Look.windowHint)
    }

    private func actionLabel(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.iconOnly)
            .font(Look.reading)
            .frame(width: 26, height: 26)
            .contentShape(.rect)
    }

    private func transcript(_ text: String, style: Look.TypeStyle = Look.reading) -> some View {
        DictationText(text, style: style)
            .lineSpacing(Look.readingLeading)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}
