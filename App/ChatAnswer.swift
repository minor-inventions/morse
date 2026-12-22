import MorseShell
import MorseVisuals
import SwiftUI

/// Reveal complete text in its final layout. No incremental reflow or delay to VoiceOver.
struct ChatAnswer: View {
    let text: AttributedString
    let animate: Bool
    @State private var revealed = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Text(text)
            .font(Look.reading)
            .foregroundStyle(CardVoices.morseInk)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textRenderer(AnswerInk(amount: !animate || reduced || revealed ? 1 : 0))
            .onAppear {
                withAnimation(reduced || !animate ? nil : .easeOut(duration: 0.38)) { revealed = true }
            }
    }
}

private struct AnswerInk: TextRenderer {
    var amount: Double
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if amount >= 1 {
            for line in layout { context.draw(line) }
            return
        }
        let count = max(1, layout.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } })
        var position = 0
        for line in layout {
            for run in line {
                for glyph in run {
                    var ink = context
                    ink.opacity = 0.32 + 0.68 * min(1, max(0, amount * 2 - Double(position) / Double(count)))
                    ink.draw(glyph)
                    position += 1
                }
            }
        }
    }
}

/// A temporary selection belongs only to this inline revision. It never edits the
/// drawing, the export, the lesson cursor or the context sent on a follow-up.
struct GuidedAnswer: View {
    let visual: VisualAttachment
    let canvas: VisualPanel
    let latest: Bool
    let previous: [VisualAttachment]
    let reduced: Bool
    @State private var selected: Int?
    @State private var manual = false
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var systemReduced

    var body: some View {
        let comparison = latest ? canvas.comparison : InlineComparison()
        let displayed = previous.first { $0.flow.revision == comparison.revision } ?? visual
        let flow = displayed.flow
        let available = latest && comparison.isCurrent && canvas.current?.revision != flow.revision
        let fresh =
            canvas.guideStart.map { $0.revision == flow.revision && ContinuousClock.now - $0.time < .seconds(1) }
            ?? false
        let reveal = fresh && !systemReduced && !reduced && !appeared
        let guide = VisualGuide(flow)
        let links = available ? guide.links : []
        VStack(spacing: Look.Space.x8) {
            ChatAnswer(text: linked(guide.text, links), animate: false)
                .environment(
                    \.openURL,
                    OpenURLAction { url in
                        guard let link = links.first(where: { destination($0.part) == url }) else { return .discarded }
                        selected = manual && selected == link.part ? nil : link.part
                        manual = true
                        canvas.cue = UUID()
                        return .handled
                    })
            InlineVisual(
                visual: displayed, canvas: canvas, latest: latest, guide: available ? selected : nil,
                current: visual.flow, previous: previous
            )
            .id(flow.revision)
            .opacity(reveal ? 0 : 1)
            .blur(radius: reveal ? Look.Space.x8 : 0)
            .onAppear { withAnimation(reveal ? .easeOut(duration: 0.5) : nil) { appeared = true } }
        }
        .task(id: available && !systemReduced && !reduced) {
            guard available, !systemReduced, !reduced, !manual,
                fresh
            else { return }
            defer { if !manual { selected = nil } }
            for link in links {
                guard !manual, !Task.isCancelled else { return }
                selected = link.part
                // timing-ok: reading time for one linked phrase, interrupted by selection or dismissal.
                try? await Task.sleep(for: .milliseconds(1750))
            }
        }
    }

    private func destination(_ part: Int) -> URL? { URL(string: "morse-guide://part/\(part)") }

    private func linked(_ text: String, _ links: [VisualGuide.Link]) -> AttributedString {
        var result = AttributedString()
        var cursor = text.startIndex
        for link in links {
            result += AttributedString(text[cursor..<link.range.lowerBound])
            var term = AttributedString(text[link.range])
            let color =
                visual.flow.scene?.kind == .airfoil && link.part == 2
                ? Look.Artwork.gold : (link.part == 0 ? Look.Artwork.sky : Look.visualLine)
            term.link = destination(link.part)
            term.foregroundColor = color
            term.underlineStyle = .single
            if selected == link.part { term.backgroundColor = color.opacity(0.24) }
            result += term
            cursor = link.range.upperBound
        }
        result += AttributedString(text[cursor...])
        return result
    }
}
