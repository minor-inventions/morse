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

/// Passive cues never edit the drawing, export or lesson cursor.
struct GuidedAnswer: View {
    let visual: VisualAttachment
    /// The answer, when it's fuller than the drawing's own caption.
    let words: String?
    let canvas: VisualPanel
    let latest: Bool
    let previous: [VisualAttachment]
    let reduced: Bool
    @State private var visible = false
    @State private var highlighted: Int?
    @Environment(\.accessibilityReduceMotion) private var systemReduced

    var body: some View {
        let comparison = latest ? canvas.comparison : InlineComparison()
        let displayed = previous.first { $0.flow.revision == comparison.revision } ?? visual
        let flow = displayed.flow
        let available = latest && comparison.isCurrent && !canvas.floating
        let fresh =
            canvas.guideStart.map { $0.revision == flow.revision && ContinuousClock.now - $0.time < .seconds(1) }
            ?? false
        let initial = available && canvas.current?.revision != flow.revision
        let reveal = VisualReveal(
            kind: flow.scene?.kind,
            fresh: fresh && initial && canvas.guideStart?.newDrawing == true,
            reduced: systemReduced || reduced)
        let cue = canvas.emphasis.flatMap { $0.revision == flow.revision ? $0 : nil }
        let enabled = available && !systemReduced && !reduced && (initial || cue != nil)
        let start = enabled ? (cue?.time ?? canvas.guideStart?.time) : nil
        VStack(spacing: Look.Space.x8) {
            if let words, displayed == visual {
                RichChatAnswer(text: words, animate: false)
            } else {
                ChatAnswer(text: AttributedString(flow.summary), animate: false)
            }
            InlineVisual(
                visual: displayed, canvas: canvas, latest: latest, guide: enabled ? highlighted : nil,
                current: visual.flow, previous: previous, reveal: reveal
            )
            .id(flow.revision)
            .onScrollVisibilityChange(threshold: 0.6) { visible = $0 }
        }
        .task(id: cue != nil && !visible ? nil : start) {
            highlighted = nil
            guard let start, cue != nil ? visible : ContinuousClock.now - start < .seconds(1) else { return }
            let parts = cue.map { [$0.part] } ?? (fresh ? VisualGuide(flow).links.map(\.part) : [])
            for part in parts {
                guard !Task.isCancelled else { return }
                highlighted = part
                // timing-ok: brief reading cue, interrupted by the next question or dismissal.
                try? await Task.sleep(for: .milliseconds(cue == nil ? 1750 : 3200))
            }
            guard !Task.isCancelled else { return }
            highlighted = nil
            if cue != nil, canvas.emphasis?.time == start { canvas.emphasis = nil }
        }
    }
}
