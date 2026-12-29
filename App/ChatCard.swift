import MorseCore
import MorseDo
import MorseShell
import SwiftUI

/// The conversation on the card: one turn per request, with room between turns; your words
/// on the right as light pills, Morse's on the left as plain text, and the steps it took as
/// a timeline per request. Steps a countdown let through stay visible when folded.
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
    @State private var tall: CGFloat = 0

    @State private var position = ScrollPosition(edge: .bottom)
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var glide: Animation? {
        reduced || model.reduceOverride == true ? nil : .timingCurve(0.22, 0.78, 0.18, 1, duration: 0.36)
    }
    @State private var fadeTop = false
    private var viewport: CGFloat { CardInset.chatHeight - (composing ? model.composerGrowth : 0) }
    var body: some View {
        let currentPill = model.sendReview == nil ? model.chatPill : nil
        let drawing = Chat.inlineDrawing(in: turns)
        let prior = drawing?.previousVisuals ?? []
        let locked = !model.canExpand || (!composing && model.expansion.open == nil && model.expansion.timeline == nil)
        ScrollView {
            VStack(spacing: Look.Space.x24) {
                ForEach(
                    turns.filter { item in
                        guard let visual = item.visual else { return true }
                        return !prior.contains { $0.flow.revision == visual.flow.revision }
                    }
                ) { turn in
                    let current = turn.id == turns.last?.id ? currentPill : nil
                    TurnView(
                        turn: turn, inline: turn.id == drawing?.id, answers: answering ? turn.choices : [],
                        message: turn.message(during: current), model: model
                    )
                }
                if let review = model.sendReview {
                    DraftReviewRow(review: review, model: model).id(review.id)
                }
            }
            .frame(width: ChatCardGlass.textWidth)
            .padding(.vertical, Look.Space.x16)
            .frame(minHeight: fits ? nil : viewport, alignment: .bottom)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { tall = $0 }
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.top, for: .sizeChanges)
        .scrollPosition($position)
        .onChange(of: tall) { before, _ in
            guard before > 0, !position.isPositionedByUser else { return }
            withAnimation(turns.last?.live == true ? glide : nil) { position.scrollTo(edge: .bottom) }
        }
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
            // The conversation fades into the black at its edges instead of being cut off by a line.
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [fadeTop && !fits ? .clear : .black, .black], startPoint: .top, endPoint: .bottom
                )
                .frame(height: 50)
                Color.black
                LinearGradient(colors: [.black, fits ? .black : .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 28)
            }
        }
        .frame(width: ChatCardGlass.width, height: fits ? min(tall, viewport) : viewport)
        .environment(\.colorScheme, .dark)
        // Move the viewport without replacing the drawing and its playback host.
        .onChange(of: turns.last?.id) {
            withAnimation(glide) { position.scrollTo(edge: .bottom) }
        }
        .onChange(of: locked) {
            if locked { withAnimation(glide) { position.scrollTo(edge: .bottom) } }
        }
        .coordinateSpace(name: "chatViewport")
        .onPreferenceChange(TypingAreas.self) { areas in model.typingAreas = areas }
        .onChange(of: model.sendReview?.id) { position.scrollTo(edge: .bottom) }
        .scrollDisabled(locked && model.sendReview == nil)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conversation with Morse")
    }
}

/// One request: its day's label where the day changes, what you asked, the steps, the reply,
/// and when the reply is a question, its answers to click.
private struct TurnView: View {
    let turn: Chat.Turn
    let inline: Bool
    let answers: [String]
    let message: Chat.Message?
    let model: PillPanel.Model
    @State private var wasLive = false

    var body: some View {
        VStack(spacing: Look.Space.x8) {
            if let day = turn.day {
                Text(day)
                    .font(Look.detailLabel)
                    .foregroundStyle(Look.capsuleInk.opacity(0.85))
                    .padding(.horizontal, Look.Space.x8)
                    .padding(.vertical, Look.Space.x2)
                    .litGlass(12) { Capsule().fill(Look.capsuleInk.opacity(0.10)) }
                    .padding(.bottom, Look.Space.x8)
            }
            let segments = turn.segments(above: message)
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                Request(text: segment.request, lift: turn.live && model.reduceOverride != true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .onAppear { if turn.live { wasLive = true } }
                let last = index == segments.count - 1
                if last && !turn.live, let visual = turn.visual, let canvas = model.canvas {
                    GuidedAnswer(
                        visual: visual, words: turn.reply == visual.flow.summary ? nil : turn.reply, canvas: canvas,
                        latest: inline,
                        previous: turn.previousVisuals,
                        reduced: model.reduceOverride == true
                    )
                    .id(visual.flow.revision)
                } else if last, let message, message.state == .preview {
                    ChatAnswer(text: AttributedString(message.text), animate: model.reduceOverride != true)
                }
                VStack(spacing: Look.Space.x8) {
                    if last, !turn.live, turn.visual == nil || model.canvas == nil, let message {
                        if turn.choices.isEmpty, turn.interruption == nil,
                            message.state == .saved || (message.state == .ended && model.composing)
                        {
                            RichChatAnswer(
                                text: message.text,
                                animate: (wasLive || message.state == .ended) && model.reduceOverride != true)
                        } else {
                            MessageRow(turn: turn, message: message, model: model)
                        }
                    }
                    ChatActivity(
                        turn: turn, segment: segment, index: index,
                        progress: last && message?.inProgress == true
                            && !(turn.live && model.composing && model.stopControl?.isVisual == true)
                            ? message?.activity : nil,
                        status: last ? turn.status(during: turn.id == model.chat.last?.id ? model.chatPill : nil) : nil,
                        model: model)
                }
                .onGeometryChange(for: CGSize?.self) { proxy in
                    last && message?.state == .ended ? proxy.size : nil
                } action: { size in
                    guard let size, model.showsChat, case .assistant(.ended) = model.stage.pill else { return }
                    model.drawn = CGSize(
                        width: size.width, height: min(CardInset.chatHeight, size.height + Look.Space.x16))
                }
            }
            if turn.live || turn.visual == nil, let draft = model.canvas?.draft, draft.inline, draft.turn == turn.id {
                DraftCard(draft: draft, reduced: model.reduceOverride == true)
            }
            if turn.live, model.composing, let stop = model.stopControl, stop.kind == .edit {
                WorkStrip(stop: stop, model: model)
                    .padding(.bottom, Look.Space.x6)
                    .background(Look.capsuleInk.opacity(0.07), in: RoundedRectangle(cornerRadius: Look.Space.x16))
            }
            if turn.live, let message, !message.inProgress { MessageRow(turn: turn, message: message, model: model) }
            if model.composing, let recovery = model.recovery, recovery.kind != .reply,
                String(recovery.entry) == turn.id
            {
                RecoveryActions(recovery: recovery, model: model)
            }
            if let note = model.memoryNote, String(note.entry) == turn.id { MemoryLine(note: note, model: model) }
            if !answers.isEmpty {
                Answers(answers: answers, choose: model.answer)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// What this answer kept or looked up, small, with a way to take it back.
private struct MemoryLine: View {
    let note: Chat.MemoryNote
    let model: PillPanel.Model

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Look.Space.x8) {
            Text(note.line).foregroundStyle(Look.capsuleInk.opacity(0.7)).lineLimit(3)
            if !note.undone, !note.change.isEmpty {
                Button("Undo") { model.undoMemory(note) }
                    .buttonStyle(.plain)
                    .litInk(.press, else: Look.capsuleInk)
                    .accessibilityHint("Takes back what Morse just remembered or forgot")
            }
        }
        .font(Look.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .litGlass(18, .press) {
                        Capsule().fill(Color.white.opacity(0.08))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Sends this answer")
        }
    }
}

/// What you asked, as a light pill.
struct Request: View {
    let text: String
    let lift: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var landed = false

    var body: some View {
        Text(text)
            .font(Look.reading)
            .litInk(else: CardVoices.yourInk)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Look.Space.x12)
            .padding(.vertical, Look.Space.x6)
            .litGlass(Look.Radius.lg) {
                RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous).fill(CardVoices.yourFill)
            }
            .frame(maxWidth: CardInset.bubbleWidth, alignment: .trailing)
            .offset(y: lift && !reduced && !landed ? Look.Space.x24 : 0)
            .onAppear {
                // An already visible request can be reused when a turn becomes live.
                // Mark it settled even when its initial appearance skipped motion.
                withAnimation(lift && !reduced ? .easeOut(duration: 0.32) : nil) { landed = true }
            }
    }
}

/// Progress and the final answer use the same typography and wrapping rules.
struct MessageRow: View {
    let turn: Chat.Turn
    let message: Chat.Message
    let model: PillPanel.Model
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    private var shimmer: Bool {
        !systemReduced && model.reduceOverride != true && (message.state == .working || message.state == .saying)
    }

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
                Button(action: model.click) {
                    ChatAnswer(text: AttributedString(message.text), animate: model.reduceOverride != true)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityHint("Opens the chat")
            } else {
                words(message.text)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // An ending is measured together with its activity footer above.
        // Both sit immediately above the transcript's bottom inset.
        .onGeometryChange(for: CGSize?.self) { geometry in
            message.state == .saved || message.state == .ended ? nil : geometry.size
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
                if shimmer {
                    // The words cut out of a light that Core Animation moves along: drawn once, not every frame.
                    Text(text)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .overlay { WordSweep(ink: CardVoices.morseInk) }
                        .mask { Text(text).fixedSize(horizontal: false, vertical: true) }
                } else {
                    Text(text)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(CardVoices.morseInk)
                }
            }
            .font(Look.reading)
            .clipped()
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(working ? "Morse is working: \(message.text)" : message.text)
    }
}

/// The card's own sizes: the chat 360 pt tall above the composer, your pills at most 70% of
/// the card's width.
@MainActor enum CardInset {
    static let chipIcon = Look.Space.x16
    static let chipTextWidth = ChatCardGlass.textWidth - chipIcon - Look.Space.x8
    static let chatHeight: CGFloat = 360
    static let bubbleWidth: CGFloat = 280
}
