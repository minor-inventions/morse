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
    let turns: [Chat.Turn]
    /// The card is open: a folded run's chip opens on click.
    let interactive: Bool
    /// The card waits for a request: a question's answers show, to click.
    let answering: Bool
    /// An answer clicked: sent as the next request, as if typed.
    let choose: (String) -> Void
    @State private var unfolded: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(spacing: Look.Space.x24) {
                ForEach(turns, id: \.id) { turn in
                    TurnView(
                        turn: turn, unfolded: unfolded.contains(turn.id), answers: answering ? turn.choices : [],
                        choose: choose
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
        .allowsHitTesting(interactive)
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
    let choose: (String) -> Void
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
            Bubble(text: turn.request, morse: false)
                .frame(maxWidth: .infinity, alignment: .trailing)
            steps.frame(maxWidth: .infinity, alignment: .leading)
            if let reply = turn.reply {
                Bubble(text: reply, morse: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !answers.isEmpty {
                Answers(answers: answers, choose: choose)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Live, each step as it happens. Ended, one chip for all of them (click to unfold), and
    /// any step a countdown let through on its own line, so it stays in sight.
    @ViewBuilder private var steps: some View {
        if turn.live || unfolded || turn.steps.count == 1 {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                ForEach(Array(turn.steps.enumerated()), id: \.offset) { _, step in
                    Chip(text: step, risky: StepWords.isGoingAhead(step))
                }
            }
            .onTapGesture { if !turn.live && turn.steps.count > 1 { toggle() } }
        } else if !turn.steps.isEmpty {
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

/// What you asked, as a light pill, or what Morse replied, as plain text.
private struct Bubble: View {
    let text: String
    let morse: Bool

    var body: some View {
        if morse {
            Text(text)
                .font(Look.reading)
                .foregroundStyle(CardVoices.morseInk)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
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
