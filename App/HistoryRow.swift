import MorseCore
import SwiftUI

/// One dictation: when, what you said, and where it went.
struct HistoryRow: View {
    let entry: RecentDictations.Entry
    let selected: Bool
    let keyboardFocus: Bool
    let copy: () -> Void
    let makeBrief: () -> Void

    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(entry.date, format: .dateTime.hour().minute())
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(Look.quiet)
                .frame(width: Self.timeWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                transcript(entry.text)
                if let answer = entry.answer {
                    transcript(answer).foregroundStyle(Look.quiet)
                }
                meta
            }
        }
        .padding(.horizontal, Look.Space.x12)
        .padding(.vertical, Look.Space.x8)
        .background(selected ? Look.selected : hovered ? Look.hover : .clear, in: .rect(cornerRadius: Look.Radius.sm))
        .overlay {
            if selected && contrast == .increased {
                RoundedRectangle(cornerRadius: Look.Radius.sm)
                    .strokeBorder(Look.quiet, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, -12)
        .contentShape(.rect)
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityActions {
            Button("Copy", action: copy)
            if selected { Button(entry.answer == nil ? "Make Brief…" : "Review coding task…", action: makeBrief) }
        }
    }

    /// Space for the time, so the text lines up down the list.
    static let timeWidth: CGFloat = 64

    /// Where it went, and what you can do with it.
    private var meta: some View {
        HStack(spacing: 6) {
            Text(entry.app.isEmpty ? "Unknown app" : entry.app)
                .fontWeight(.medium)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if selected {
                if entry.answer == nil {
                    Button(action: makeBrief) { actionLabel("Make Brief…", symbol: "square.and.pencil") }
                        .help("Make Brief…")
                } else {
                    Button("Review coding task…", action: makeBrief)
                }
            }
            Button(action: copy) {
                actionLabel("Copy", symbol: "doc.on.doc")
            }
            .help("Copy (⌘C)")
            .keyboardShortcut(selected && keyboardFocus ? KeyboardShortcut("c", modifiers: .command) : nil)
            .opacity(selected || hovered ? 1 : 0)
            .disabled(!selected && !hovered)
            .accessibilityHidden(!selected)
        }
        .buttonStyle(.borderless)
        .tint(Look.quiet)
        .font(Look.callout)
        .foregroundStyle(Look.quiet)
    }

    private func actionLabel(_ title: LocalizedStringKey, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.iconOnly)
            .font(Look.reading)
            .frame(width: 26, height: 26)
            .contentShape(.rect)
    }

    private func transcript(_ text: String) -> some View {
        Text(text)
            .font(Look.reading)
            .lineSpacing(Look.readingLeading)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}
