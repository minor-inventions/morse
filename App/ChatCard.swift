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
    @State private var fadeTop = false
    private var viewport: CGFloat { CardInset.chatHeight - (composing ? model.composerGrowth : 0) }
    var body: some View {
        let currentPill = model.chatPill
        let locked = !model.canExpand || (!composing && model.expansion.open == nil && model.expansion.timeline == nil)
        ScrollView {
            VStack(spacing: Look.Space.x24) {
                ForEach(turns) { turn in
                    let current = turn.id == turns.last?.id ? currentPill : nil
                    TurnView(
                        turn: turn, answers: answering ? turn.choices : [],
                        message: turn.message(during: current), model: model
                    )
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
    let answers: [String]
    let message: Chat.Message?
    let model: PillPanel.Model

    var body: some View {
        VStack(spacing: Look.Space.x8) {
            if let day = turn.day {
                Text(day)
                    .font(Look.detailLabel)
                    .foregroundStyle(Look.capsuleInk.opacity(0.85))
                    .padding(.horizontal, Look.Space.x8)
                    .padding(.vertical, Look.Space.x2)
                    .background(Look.capsuleInk.opacity(0.10), in: Capsule())
                    .padding(.bottom, Look.Space.x8)
            }
            let segments = turn.segments(above: message)
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                Request(text: segment.request).frame(maxWidth: .infinity, alignment: .trailing)
                Activity(
                    turn: turn, segment: segment, index: index,
                    progress: index == segments.count - 1 && message?.inProgress == true ? message : nil,
                    model: model)
            }
            if turn.live, let draft = model.canvas?.draft, draft.inline, draft.turn == turn.id {
                DraftCard(draft: draft)
            } else if let visual = turn.visual, let canvas = model.canvas {
                InlineVisual(
                    visual: visual, canvas: canvas,
                    latest: turn.id == model.chat.last?.id || model.chat.last?.aboutDrawing == visual.flow.revision)
            }
            if let message, !message.inProgress { MessageRow(turn: turn, message: message, model: model) }
            if !answers.isEmpty {
                Answers(answers: answers, choose: model.answer)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Each correction owns its own disclosure. The live action stays below the history.
private struct Activity: View {
    let turn: Chat.Turn
    let segment: Chat.Turn.Segment
    let index: Int
    let progress: Chat.Message?
    let model: PillPanel.Model

    private var id: Chat.StepID { .init(turn: turn.id, index: index) }
    private var open: Bool { model.canExpand && model.expansion.showsTimeline(id, steps: segment.steps.indices) }

    var body: some View {
        let steps = segment.steps
        let singleTyping = steps.count == 1 && turn.fullTyping[steps.startIndex] != nil && progress == nil
        let inline = progress?.state == .working
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            ForEach(open || singleTyping ? Array(steps.indices) : segment.riskyIndices, id: \.self) { offset in
                if let full = turn.fullTyping[offset] {
                    ChatTypingStep(id: .init(turn: turn.id, index: offset), full: full, live: false, model: model) {
                        text, expanded in
                        step(text, risky: false, expanded: expanded)
                    }
                } else {
                    step(steps[offset], risky: StepWords.isGoingAhead(steps[offset]), expanded: true)
                }
            }
            HStack(alignment: .top, spacing: Look.Space.x8) {
                if inline, let progress {
                    indicator.padding(.top, Look.Space.x2)
                    MessageRow(turn: turn, message: progress, model: model)
                }
                if !steps.isEmpty && !singleTyping { disclosure.layoutPriority(1) }
            }
            if let progress, !inline {
                MessageRow(turn: turn, message: progress, model: model)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @ViewBuilder private var indicator: some View {
        if reduced {
            Image(systemName: "ellipsis").foregroundStyle(CardVoices.morseInk)
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                Circle().trim(from: 0, to: 0.72)
                    .stroke(CardVoices.morseInk, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(
                        .degrees(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360))
            }
            .frame(width: CardInset.chipIcon, height: CardInset.chipIcon)
            .accessibilityHidden(true)
        }
    }

    private var disclosure: some View {
        Button {
            withAnimation(reduced ? nil : .easeOut(duration: 0.16)) {
                model.expansion.toggleTimeline(id, steps: segment.steps.indices)
            }
        } label: {
            HStack(spacing: Look.Space.x4) {
                if !turn.live {
                    if turn.id == model.chat.last?.id, case .assistant(.ended(let ending, _)) = model.chatPill,
                        ending != .done
                    {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Look.warning)
                    } else {
                        Image(systemName: "checkmark").foregroundStyle(Look.success)
                    }
                }
                Text(Chat.folded(segment.steps.count))
                if model.canExpand { Image(systemName: open ? "chevron.down" : "chevron.right") }
            }
            .foregroundStyle(Look.capsuleInk.opacity(0.76))
            .font(Look.detailLabel)
            .padding(.vertical, Look.Space.x4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(!model.canExpand)
        .accessibilityHint(open ? "Hide steps" : "Show steps")
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: TypingAreas.self, value: [geometry.frame(in: .named("chatViewport"))])
            }
        }
    }

    private func step(_ text: String, risky: Bool, expanded: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Look.Space.x8) {
            Image(systemName: risky ? "exclamationmark.triangle.fill" : "checkmark")
                .foregroundStyle(risky ? Look.warning : Look.capsuleInk.opacity(0.62))
                .frame(width: CardInset.chipIcon)
            Text(text).lineLimit(expanded ? nil : 1).fixedSize(horizontal: false, vertical: true)
        }
        .font(Look.detailLabel)
        .foregroundStyle(risky ? Look.warning : Look.capsuleInk.opacity(0.78))
        .padding(.vertical, Look.Space.x4)
        .background(alignment: .bottomLeading) {
            if open {
                Rectangle().fill(Look.capsuleInk.opacity(0.24))
                    .frame(width: 1, height: Look.Space.x8)
                    .offset(x: CardInset.chipIcon / 2, y: Look.Space.x6)
            }
        }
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
                TimelineView(.animation(minimumInterval: 1 / 30, paused: message.state != .saying || reduceMotion)) {
                    context in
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
        guard message.state == .saying else { return AnyShapeStyle(primary) }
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

/// The card's own sizes: the chat 360 pt tall above the composer, your pills at most 70% of
/// the card's width.
@MainActor enum CardInset {
    static let chipIcon = Look.Space.x16
    static let chipTextWidth = ChatCardGlass.textWidth - chipIcon - Look.Space.x8
    static let chatHeight: CGFloat = 360
    static let bubbleWidth: CGFloat = 280
}
