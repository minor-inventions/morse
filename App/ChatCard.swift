import MorseCore
import MorseDo
import MorseShell
import SwiftUI

/// The conversation on the card: one turn per request, with room between turns; your words
/// on the right as light pills, Morse's on the left as plain text, and the steps it took as
/// small chips grouped by message once the run ends (except steps a countdown let through).
/// The newest turn sits at the bottom, by the composer; older ones scroll away under the card's
/// top edge.
struct ChatBubbles: View {
    let model: PillPanel.Model
    /// The panel clears its chat on close. Keep the outgoing view's turns for its fade.
    let turns: [Chat.Turn]
    let composing: Bool
    /// The card waits for a request: a question's answers show, to click.
    let answering: Bool
    /// As tall as its turns, up to the card's height, rather than always that tall.
    var fits = false
    @State private var unfolded: Set<String> = []
    @State private var tall: CGFloat = 0

    @State private var position = ScrollPosition(edge: .bottom)
    @State private var fadeTop = false
    private var viewport: CGFloat { CardInset.chatHeight - (composing ? model.composerGrowth : 0) }
    var body: some View {
        let currentPill = model.chatPill
        let locked = !model.canExpand || (!composing && model.expansion.open == nil)
        ScrollView {
            VStack(spacing: Look.Space.x24) {
                ForEach(turns) { turn in
                    let current = turn.id == turns.last?.id ? currentPill : nil
                    TurnView(
                        turn: turn, unfolded: unfolded.contains(turn.id), answers: answering ? turn.choices : [],
                        message: turn.message(during: current), model: model
                    ) {
                        if unfolded.contains(turn.id) { unfolded.remove(turn.id) } else { unfolded.insert(turn.id) }
                    }
                }
            }
            .frame(width: ChatCardGlass.textWidth)
            .padding(.vertical, Look.Space.x16)
            .frame(minHeight: fits ? nil : viewport, alignment: .bottom)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { tall = $0 }
        }
        .defaultScrollAnchor(.bottom)
        .scrollPosition($position)
        .onChange(of: viewport) {
            if !position.isPositionedByUser { position.scrollTo(edge: .bottom) }
        }
        .scrollIndicators(.never)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 1
        } action: { _, clipped in
            fadeTop = clipped
        }
        .mask {
            if fadeTop && !fits {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 50)
                    Color.black
                }
            } else {
                Color.black
            }
        }
        .frame(width: ChatCardGlass.width, height: fits ? min(tall, viewport) : viewport)
        .environment(\.colorScheme, .dark)
        // Start each new request at the bottom, even after reading older history.
        .id(turns.last?.id)
        // Returning from a scrolled expansion to progress, a countdown or an ending
        // always starts a bottom-anchored viewport before locking it.
        .id(locked)
        // Replacing the viewport must never leave the previous conversation over the answers.
        .transition(.identity)
        .coordinateSpace(name: "chatViewport")
        .onPreferenceChange(TypingAreas.self) { areas in model.typingAreas = areas }
        .scrollDisabled(locked)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conversation with Morse")
    }
}

/// One request: its day's label where the day changes, what you asked, the steps, the reply,
/// and when the reply is a question, its answers to click.
private struct TurnView: View {
    let turn: Chat.Turn
    let unfolded: Bool
    let answers: [String]
    let message: Chat.Message?
    let model: PillPanel.Model
    let toggle: () -> Void

    var body: some View {
        VStack(spacing: Look.Space.x8) {
            if let day = turn.day {
                Text(day)
                    .font(Look.detailLabel)
                    .foregroundStyle(Look.capsuleInk.opacity(0.85))
                    .padding(.horizontal, Look.Space.x8)
                    .padding(.vertical, Look.Space.x2)
                    .chipFill()
                    .padding(.bottom, Look.Space.x8)
            }
            ForEach(Array(turn.segments(above: message).enumerated()), id: \.offset) { _, segment in
                Request(text: segment.request).frame(maxWidth: .infinity, alignment: .trailing)
                steps(segment).frame(maxWidth: .infinity, alignment: .leading)
            }
            if turn.live, let draft = model.canvas?.draft, draft.inline, draft.turn == turn.id {
                DraftCard(draft: draft)
            } else if let visual = turn.visual, let canvas = model.canvas {
                InlineVisual(
                    visual: visual, canvas: canvas,
                    latest: turn.id == model.chat.last?.id || model.chat.last?.aboutDrawing == visual.flow.revision)
            }
            if let message { MessageRow(turn: turn, message: message, model: model) }
            if !answers.isEmpty {
                Answers(answers: answers, choose: model.answer)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Live, each step as it happens. Ended, one chip per group (click to unfold), and
    /// any step a countdown let through on its own line, so it stays in sight.
    @ViewBuilder private func steps(_ segment: Chat.Turn.Segment) -> some View {
        let chips = segment.steps
        if !chips.isEmpty && (turn.live || unfolded || chips.count == 1) {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                ForEach(chips.indices, id: \.self) { index in
                    let step = chips[index]
                    if let full = turn.fullTyping[index] {
                        ChatTypingStep(id: .init(turn: turn.id, index: index), full: full, live: false, model: model) {
                            text, expanded in
                            Chip(text: text, risky: false, expanded: expanded)
                        }
                    } else if unfolded {
                        Button(action: toggle) { Chip(text: step, risky: StepWords.isGoingAhead(step)) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Hides the steps")
                    } else {
                        Chip(text: step, risky: StepWords.isGoingAhead(step))
                    }
                }
            }
            .background {
                // The gaps between chips can also fold a group made entirely of typing steps.
                if unfolded { Color.clear.contentShape(Rectangle()).onTapGesture(perform: toggle) }
            }
        } else if !chips.isEmpty {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                Button(action: toggle) { Chip(text: Chat.folded(chips.count), risky: false) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows each step")
                ForEach(segment.riskyIndices, id: \.self) {
                    Chip(text: chips[$0], risky: true)
                }
            }
        }
    }
}

/// A step: small and quiet, so the conversation reads first. One a countdown let through
/// is marked.
private struct Chip: View {
    let text: String
    let risky: Bool
    var expanded = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: CardInset.chipGap) {
            Image(systemName: risky ? "exclamationmark.triangle.fill" : "checkmark")
                .foregroundStyle(risky ? Look.warning : Look.success)
                .frame(width: CardInset.chipIcon)
            Text(text)
                .lineLimit(expanded ? nil : 1)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Look.detailLabel)
        .foregroundStyle(Look.capsuleInk.opacity(0.85))
        .padding(.horizontal, CardInset.chipPadding)
        .padding(.vertical, Look.Space.x4)
        .modifier(ChipFill(expanded: expanded))
    }
}

/// A question's answers, one button each, in a row (a column when they don't fit): neutral like
/// the composer's field, no accent color. Each shows whole, as it's sent: a click sends it as the
/// next request.
private struct Answers: View {
    let answers: [String]
    let choose: (String) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Look.Space.x8) { buttons }
            VStack(alignment: .leading, spacing: Look.Space.x8) { buttons }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Answers")
    }

    @ViewBuilder private var buttons: some View {
        ForEach(answers, id: \.self) { answer in
            Button {
                choose(answer)
            } label: {
                Text(answer)
                    .font(Look.reading)
                    .foregroundStyle(Look.capsuleInk)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Look.Space.x12)
                    .padding(.vertical, Look.Space.x6)
                    .background(Color.white.opacity(0.08), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Sends this answer")
        }
    }
}

/// What you asked, as a light pill.
private struct Request: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Look.reading)
            .foregroundStyle(CardVoices.yourInk)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Look.Space.x12)
            .padding(.vertical, Look.Space.x6)
            .background(CardVoices.yourFill, in: RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous))
            .frame(maxWidth: CardInset.bubbleWidth, alignment: .trailing)
    }
}

/// Progress and the answer share a single reply row. Only the ink changes as work ends.
private struct MessageRow: View {
    let turn: Chat.Turn
    let message: Chat.Message
    let model: PillPanel.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if case .countdown(let remaining) = message.state {
                Countdown(text: message.text, remaining: remaining, model: model, inChat: true)
            } else if let index = message.typingIndex {
                ChatTypingStep(id: .init(turn: turn.id, index: index), full: message.text, live: true, model: model) {
                    text, expanded in
                    words(text, expanded: expanded)
                }
            } else if message.state == .ended {
                Button(action: model.click) { words(message.text).multilineTextAlignment(.leading) }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityHint("Opens the chat")
            } else {
                words(message.text)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The countdown and ending use the pill’s click area. Typing steps report their own.
        // Both sit immediately above the transcript's bottom inset.
        .onGeometryChange(for: CGSize?.self) { geometry in
            message.state == .saved ? nil : geometry.size
        } action: { size in
            guard let size, model.showsChat, case .assistant = model.stage.pill else { return }
            model.drawn = CGSize(width: size.width, height: min(CardInset.chatHeight, size.height + Look.Space.x16))
        }
    }

    private func words(_ text: String, expanded: Bool = false) -> some View {
        let working = message.inProgress
        // Keep the action verb or the newest words of a caption in the two visible lines.
        // VoiceOver always gets the whole message.
        return Text(text)
            .lineLimit(working && !expanded ? 2 : nil)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: message.state == .saying ? .bottomLeading : .topLeading) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !working || reduceMotion)) { context in
                    Text(text)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(ink(at: context.date))
                }
            }
            .font(Look.reading)
            .clipped()
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(working ? "Morse is working: \(message.text)" : message.text)
    }

    private func ink(at date: Date) -> AnyShapeStyle {
        let primary = CardVoices.morseInk
        guard message.inProgress else { return AnyShapeStyle(primary) }
        let secondary = primary.opacity(0.7)
        guard !reduceMotion else { return AnyShapeStyle(secondary) }
        // The highlight starts and ends beyond the text so the repeat is invisible.
        let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
        let center = phase * 1.8 - 0.4
        return AnyShapeStyle(
            LinearGradient(
                colors: [secondary, primary.opacity(0.92), secondary],
                startPoint: UnitPoint(x: center - 0.35, y: 0.5),
                endPoint: UnitPoint(x: center + 0.35, y: 0.5)))
    }
}

extension View {
    /// A step's or a day's faint fill on the card, a little stronger with Increase Contrast.
    fileprivate func chipFill() -> some View { modifier(ChipFill()) }
}

private struct ChipFill: ViewModifier {
    var expanded = false
    @Environment(\.solidAssistantControls) private var solid

    func body(content: Content) -> some View {
        let fill = Color.white.opacity(solid ? 0.16 : 0.08)
        if expanded {
            content.background(fill, in: RoundedRectangle(cornerRadius: Look.Radius.md))
        } else {
            content.background(fill, in: Capsule())
        }
    }
}

/// The card's own sizes: the chat 360 pt tall above the composer, your pills at most 70% of
/// the card's width.
@MainActor enum CardInset {
    static let chipPadding = Look.Space.x8
    static let chipIcon = Look.Space.x16
    static let chipGap = Look.Space.x4
    static let chipTextWidth = ChatCardGlass.textWidth - 2 * chipPadding - chipIcon - chipGap
    static let chatHeight: CGFloat = 360
    static let bubbleWidth: CGFloat = 280
}
