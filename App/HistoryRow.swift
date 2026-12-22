import MorseShell
import SwiftUI

/// One dictation: when, what you said, and where it went.
struct HistoryRow: View {
    let entry: RecentDictations.Entry
    let selected: Bool
    let keyboardFocus: Bool
    let copied: Bool
    let copy: () -> Void
    let polish: (() -> Void)?

    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            transcript(entry.text)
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
            Button("Copy dictation", action: copy)
            if let polish { Button("Polish with Claude…", action: polish) }
        }
    }

    /// Where it went, and what you can do with it.
    private var meta: some View {
        HStack(spacing: Look.Space.x6) {
            AppIcon(bundleID: entry.bundleID)
            Text(entry.app.isEmpty ? "Unknown app" : entry.app)
                .font(Look.detailLabel)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("·").accessibilityHidden(true)
            Text(entry.date, format: .dateTime.hour().minute())
                .font(Look.callout, tabular: true).fixedSize()
            Spacer(minLength: 0)
            if let polish, hovered || selected {
                Button(action: polish) { actionLabel("Polish with Claude…", symbol: "wand.and.stars") }
                    .help("Polish with Claude…")
            }
            Button(action: copy) {
                actionLabel(copied ? "Copied" : "Copy dictation", symbol: copied ? "checkmark" : "doc.on.doc")
            }
            .help("Copy dictation (⌘C)")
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
