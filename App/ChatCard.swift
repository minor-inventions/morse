import MorseCore
import MorseDo
import MorseShell
import SwiftUI

/// The conversation on the card: one turn per request, with room between turns; your words
/// on the right as light pills, Morse's on the left as plain text, and the steps it took as
/// small chips that fold into one once the run ends (but for any step a countdown let through).
/// The newest turn sits at the bottom, by the composer; older ones scroll away under the card's
/// top edge.
struct ChatBubbles: View {
    let model: PillPanel.Model
    let composing: Bool
    /// The card waits for a request: a question's answers show, to click.
    let answering: Bool
    @State private var unfolded: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(spacing: Look.Space.x24) {
                ForEach(model.chat) { turn in
                    let current = turn.id == model.chat.last?.id ? model.stage.pill : nil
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
            .frame(minHeight: CardInset.chatHeight, alignment: .bottom)
        }
        .defaultScrollAnchor(.bottom)
        .scrollIndicators(.never)
        .frame(width: ChatCardGlass.width, height: CardInset.chatHeight)
        .environment(\.colorScheme, .dark)
        // Start each new request at the bottom, even after reading older history.
        .id(model.chat.last?.id)
        .scrollDisabled(!composing)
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
            Request(text: turn.request)
                .frame(maxWidth: .infinity, alignment: .trailing)
            steps.frame(maxWidth: .infinity, alignment: .leading)
            if let message { MessageRow(message: message, model: model) }
            if !answers.isEmpty {
                Answers(answers: answers, choose: model.answer)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Live, each step as it happens. Ended, one chip for all of them (click to unfold), and
    /// any step a countdown let through on its own line, so it stays in sight.
    @ViewBuilder private var steps: some View {
        let chips = turn.chips(above: message)
        if !chips.isEmpty && (turn.live || unfolded || chips.count == 1) {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                ForEach(Array(chips.enumerated()), id: \.offset) { _, step in
                    Chip(text: step, risky: StepWords.isGoingAhead(step))
                }
            }
            .onTapGesture { if !turn.live && turn.steps.count > 1 { toggle() } }
        } else if !chips.isEmpty {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                Button(action: toggle) { Chip(text: Chat.folded(turn.steps.count), risky: false) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows each step")
                ForEach(turn.risky, id: \.self) { Chip(text: $0, risky: true) }
            }
        }
    }
}

/// A step: small and quiet, so the conversation reads first. One a countdown let through
/// is marked.
private struct Chip: View {
    let text: String
    let risky: Bool

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: risky ? "exclamationmark.triangle.fill" : "checkmark")
                .foregroundStyle(risky ? Look.warning : Look.success)
        }
        .font(Look.detailLabel)
        .foregroundStyle(Look.capsuleInk.opacity(0.85))
        .lineLimit(1)
        .padding(.horizontal, Look.Space.x8)
        .padding(.vertical, Look.Space.x4)
        .chipFill()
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
    let message: Chat.Message
    let model: PillPanel.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if message.state == .countdown {
                Countdown(text: message.text, model: model, inChat: true)
            } else {
                words
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The panel passes clicks through everywhere except the countdown and the ending.
        // Both sit immediately above the transcript's bottom inset.
        .onGeometryChange(for: CGSize?.self) { geometry in
            message.state == .saved ? nil : geometry.size
        } action: { size in
            guard let size, model.showsChat, case .assistant = model.stage.pill else { return }
            model.drawn = CGSize(width: size.width, height: min(CardInset.chatHeight, size.height + Look.Space.x16))
        }
    }

    private var words: some View {
        let working = message.state == .working
        let ended: Bool = if case .ended = message.state { true } else { false }
        // Measure at most two lines while running. The visible text keeps the latest
        // words in view without an ellipsis. VoiceOver always gets the whole message.
        return Text(message.text)
            .lineLimit(working ? 2 : nil)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottomLeading) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !working || reduceMotion)) { context in
                    Text(message.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(ink(at: context.date))
                }
            }
            .font(Look.reading)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { if ended { model.click() } }
            .allowsHitTesting(ended)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(working ? "Morse is working: \(message.text)" : message.text)
            .accessibilityAddTraits(ended ? .isButton : [])
            .accessibilityHint(ended ? "Opens the chat" : "")
    }

    private func ink(at date: Date) -> AnyShapeStyle {
        let primary = CardVoices.morseInk
        guard message.state == .working else { return AnyShapeStyle(primary) }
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
    @Environment(\.solidAssistantControls) private var solid

    func body(content: Content) -> some View {
        content.background(Color.white.opacity(solid ? 0.16 : 0.08), in: Capsule())
    }
}

/// The card's own sizes: the chat 360 pt tall above the composer, your pills at most 70% of
/// the card's width.
enum CardInset {
    static let chatHeight: CGFloat = 360
    static let bubbleWidth: CGFloat = 280
}
