import MorseDictation
import MorseModels
import MorseShell
import MorseSpeech
import SwiftUI

extension SetupView {
    private var original: String {
        #if DEBUG
            if let text = model.snapshotTried { return text }
        #endif
        return draft.text
    }

    private var result: String {
        #if DEBUG
            if model.snapshotSetup != nil { return "Hey Sam, can we move dinner to seven? I’m running late." }
        #endif
        return polished
    }

    private var destination: String {
        guard let choice else { return "" }
        return model.providers.title(choice.item) + " · " + model.providers.label(choice)
    }

    var disclosure: String {
        if choice?.item == .onDevice {
            return "Morse will use \(destination) on this Mac when your words need polishing."
        }
        return
            "When cleanup is needed, Morse will send dictation text to \(destination). Audio stays on this Mac. Your plan or API charges apply."
    }

    private var question: String {
        guard let choice else { return "Want to tidy up pauses and punctuation?" }
        if choice.item == .onDevice { return "Polish on this Mac with \(model.providers.label(choice))?" }
        return "Send this draft to \(destination) for polishing? Your plan or API charges apply."
    }

    @ViewBuilder func writing(_ compact: Bool) -> some View {
        switch page {
        case .example:
            Text("Example · As spoken").font(Look.readingMedium)
            note("um can you pick up milk eggs and coffee")
            heading("Can you pick up milk, eggs, and coffee?", compact)
            HStack(spacing: 16) {
                primary("Set up polishing", providers)
                Button("Try dictation first") { go(.practice) }.buttonStyle(.plain)
            }
        case .draft:
            heading(original, compact)
            if polishing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Polishing with " + destination)
                    Button("Cancel") { polishing = false }
                }
            } else {
                note(question)
                if let failure { note(failure) }
                HStack(spacing: 16) {
                    primary(choice == nil ? "Choose how to polish" : "Polish my words") {
                        if choice == nil { providers() } else { failure = nil; polishing = true }
                    }
                    Button("Keep as spoken") { go(.finish) }.buttonStyle(.plain)
                }
                if choice != nil { Button("Change model", action: providers).buttonStyle(.plain) }
            }
        case .result:
            SetupSentence(
                text: comparing ? original : result, original: original, compact: compact,
                animate: !reduced && result != original)
            Text(result == original ? "No changes needed" : "As spoken").font(Look.readingMedium)
            if result != original { note(original) }
            HStack(spacing: 16) {
                primary("Use for dictation") { go(.confirm) }
                Button("Just this once") { go(.finish) }.buttonStyle(.plain)
                if result != original {
                    Text("Hold to compare").foregroundStyle(Look.quiet)
                        .gesture(
                            DragGesture(minimumDistance: 0).onChanged { _ in comparing = true }
                                .onEnded { _ in comparing = false }
                        )
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { comparing.toggle() }
                }
            }
        default: EmptyView()
        }
    }

    func polish() async {
        guard let choice else { return }
        do {
            let reply = try await model.providers.polishPractice(draft.text, choice: choice, revision: revision)
            guard !Task.isCancelled, polishing, page == .draft else { return }
            polished = reply
            go(.result)
        } catch {
            guard !Task.isCancelled else { return }
            polishing = false
            failure =
                "Couldn’t polish this draft. "
                + ((error as? CleanupError)?.reason(provider: destination) ?? "Try again.")
        }
    }

    func save() {
        guard let choice, revision == model.providers.credentialRevision, model.apply(choice) else {
            failure = "The model or account changed. Choose it again."
            return
        }
        go(.finish)
    }
}

private struct SetupSentence: View {
    let text: String
    let original: String
    let compact: Bool
    let animate: Bool
    @State private var landed = false

    /// Keep long dictations readable without a quadratic diff on the UI thread.
    private var marked: AttributedString {
        var value = AttributedString(text)
        guard text != original, text.utf8.count < 1024, original.utf8.count < 1024 else { return value }
        for change in text.difference(from: original).insertions {
            guard case .insert(let offset, let letter, _) = change, letter.isPunctuation else { continue }
            let start = value.characters.index(value.startIndex, offsetBy: offset)
            let end = value.characters.index(after: start)
            value[start..<end].backgroundColor = Look.setupGold.opacity(0.38)
        }
        return value
    }

    var body: some View {
        Text(marked)
            .font(Look.setupTitle(compact)).tracking(-1)
            .textRenderer(PeriodFlight(progress: landed || !animate || !text.hasSuffix(".") ? 1 : 0))
            .fixedSize(horizontal: false, vertical: true)
            .onAppear {
                guard animate else { return }
                withAnimation(.easeOut(duration: 0.28)) { landed = true }
            }
    }
}

/// Draw the last period at the end of the actual line, including after wrapping.
private struct PeriodFlight: TextRenderer {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout { for run in line { context.draw(run) } }
        guard progress < 1, let last = layout.last?.last?.last else { return }
        let target = last.typographicBounds.rect
        let x = 9 + (target.midX - 9) * progress
        let y = -46 + (target.maxY + 36) * progress - 48 * sin(progress * .pi)
        let radius = 8 - 5 * progress
        context.fill(
            Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)),
            with: .foreground)
    }
}
