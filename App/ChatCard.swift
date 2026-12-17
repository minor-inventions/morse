import MorseCore
import MorseDo
import MorseShell
import SwiftUI

/// The pill, clicked open: a card to write a request in, or dictate one into (the mic, or
/// the dictation key). Return sends it to the assistant like a spoken one; Esc closes the
/// card. Right-click clears the chat.
struct ComposeFace: View {
    let compose: Pill.Compose
    @Bindable var model: PillPanel.Model
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Message Morse…", text: $model.draft)
                .textFieldStyle(.plain)
                .font(Look.reading)
                .foregroundStyle(Look.capsuleInk)
                .focused($focused)
                .onSubmit(send)
                .accessibilityLabel("Message Morse")
            Spacer(minLength: Look.Space.x8)
            HStack(spacing: Look.Space.x8) {
                mic
                Spacer(minLength: 0)
                Button("Send ⏎", action: send)
                    .buttonStyle(CardButton(prominent: true))
                    .disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .font(Look.callout)
            .lineLimit(1)
        }
        .padding(.leading, Look.Space.x20)
        .padding(.trailing, Look.Space.x16)
        .padding(.top, Look.Space.x16)
        .padding(.bottom, Look.Space.x12)
        .frame(width: CardInset.size.width, height: CardInset.size.height)
        .environment(\.colorScheme, .dark)
        .onExitCommand(perform: model.close)
        .onAppear { focused = true }
        .contextMenu {
            if !model.chat.isEmpty {
                Button("Clear Chat", role: .destructive, action: model.clearChat)
            }
        }
    }

    /// Dictates into the card, hands-free: click to start, click again to finish. While it
    /// listens (by the mic or the dictation key), it says so.
    private var mic: some View {
        Button(action: model.dictate) {
            HStack(spacing: Look.Space.x6) {
                Image(systemName: compose == .listening ? "waveform" : "mic.fill")
                switch compose {
                case .ready: EmptyView()
                case .listening: Text("Listening…")
                case .working: Text("Writing it down…")
                }
            }
            .foregroundStyle(compose == .listening ? Look.recording : Look.capsuleInk.opacity(0.7))
            .frame(minWidth: Look.hitTarget, minHeight: Look.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(compose == .listening ? "Finish dictating" : "Dictate")
        .help(model.dictationKey.isEmpty ? "Dictate" : "Dictate (\(model.dictationKey))")
    }

    private func send() {
        let text = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.send(text)
    }
}

private struct CardButton: ButtonStyle {
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Look.label)
            .foregroundStyle(Look.capsuleInk)
            .padding(.horizontal, Look.Space.x12)
            .frame(height: CardInset.buttonHeight)
            .background(
                prominent ? AnyShapeStyle(Look.accent) : AnyShapeStyle(Color.white.opacity(0.12)), in: Capsule()
            )
            .contentShape(Capsule())
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(enabled ? 1 : 0.5)
    }
}

/// The conversation above the card: one turn per request, with room between turns; your
/// words on the right, Morse's on the left, and the steps it took as small chips that fold
/// into one once the run ends (but for any step a countdown let through). The oldest fade
/// out at the top. With `backdrop`, one soft blur sits behind the whole column.
struct ChatBubbles: View {
    let turns: [Chat.Turn]
    /// The card is open: a folded run's chip opens on click.
    let interactive: Bool
    let backdrop: Bool
    @State private var unfolded: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: Look.Space.x24) {
                ForEach(turns) { turn in
                    TurnView(turn: turn, unfolded: unfolded.contains(turn.id)) {
                        if unfolded.contains(turn.id) { unfolded.remove(turn.id) } else { unfolded.insert(turn.id) }
                    }
                }
            }
            .frame(width: CardInset.size.width)
            .padding(.horizontal, Look.Space.x24)
            .padding(.vertical, Look.Space.x16)
            .background { if backdrop { ChatBackdrop() } }
        }
        .frame(width: CardInset.chatWidth, height: CardInset.chatHeight, alignment: .bottom)
        // The top fades out, so the conversation reads as going back in time. The mask reaches
        // past the sides and under the card, so the backdrop's feather and the bubbles'
        // shadows run out softly there rather than stopping at a line.
        .mask {
            LinearGradient(
                stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.3)], startPoint: .top,
                endPoint: .bottom
            )
            .padding(.horizontal, -CardInset.backdropSpread)
            .padding(.bottom, -CardInset.backdropSpread)
        }
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(interactive)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conversation with Morse")
    }
}

/// One request: its day's label where the day changes, what you asked, the steps, the reply.
private struct TurnView: View {
    let turn: Chat.Turn
    let unfolded: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(spacing: Look.Space.x8) {
            if let day = turn.day {
                Text(day)
                    .font(Look.detailLabel)
                    .foregroundStyle(Look.capsuleInk.opacity(0.75))
                    .padding(.horizontal, Look.Space.x8)
                    .padding(.vertical, Look.Space.x2)
                    .pillGlass(in: Capsule(), quiet: true)
                    .padding(.bottom, Look.Space.x8)
            }
            Bubble(text: turn.request, morse: false)
                .frame(maxWidth: .infinity, alignment: .trailing)
            steps.frame(maxWidth: .infinity, alignment: .leading)
            if let reply = turn.reply {
                Bubble(text: reply, morse: true)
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
        .foregroundStyle(Look.capsuleInk.opacity(0.72))
        .lineLimit(1)
        .padding(.horizontal, Look.Space.x8)
        .padding(.vertical, Look.Space.x4)
        .pillGlass(in: Capsule(), quiet: true)
    }
}

/// What you asked, or what Morse replied.
private struct Bubble: View {
    let text: String
    let morse: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x2) {
            if morse {
                Text("Morse").font(Look.detailLabel).foregroundStyle(Look.accentText)
            }
            Text(text)
                .font(Look.reading)
                .foregroundStyle(Look.capsuleInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Look.Space.x16)
        .padding(.vertical, Look.Space.x12)
        // The glass hugs the words; the frame only caps how wide a bubble gets.
        .pillGlass(in: RoundedRectangle(cornerRadius: CardInset.bubbleRadius, style: .continuous))
        .frame(maxWidth: CardInset.bubbleWidth, alignment: morse ? .leading : .trailing)
    }
}

/// One soft blur behind the whole conversation, feathered at its edges so there's no hard
/// rectangle: the bubbles read over a busy page. Drawn once; the mask never animates. With
/// Reduce Transparency or Increase Contrast, a solid ink panel instead.
private struct ChatBackdrop: View {
    @Environment(\.solidAssistantControls) private var solid

    var body: some View {
        Group {
            if solid {
                Rectangle().fill(Look.capsule)
            } else {
                Rectangle().fill(.regularMaterial)
            }
        }
        .mask {
            RoundedRectangle(cornerRadius: CardInset.backdropRadius, style: .continuous)
                .padding(CardInset.backdropSpread)
                .blur(radius: CardInset.backdropFeather)
        }
        // Laid out `backdropSpread` past the column on every side, where its feather has run
        // out, with the rounded edge on the column's.
        .padding(-CardInset.backdropSpread)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// The pill's dark glass on another shape: the chat's bubbles. `quiet`: a lighter tint,
    /// for what should recede (steps, the day).
    func pillGlass<S: InsettableShape>(in shape: S, quiet: Bool = false) -> some View {
        modifier(PillGlass(shape: shape, quiet: quiet))
    }
}

private struct PillGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let quiet: Bool
    @Environment(\.solidAssistantControls) private var solid

    func body(content: Content) -> some View {
        if solid {
            content.background(Look.capsule, in: shape)
        } else if #available(macOS 26, *) {
            content
                .background(Color.black.opacity(quiet ? 0.36 : 0.58), in: shape.inset(by: 1))
                .glassEffect(.regular, in: shape)
                .environment(\.appearsActive, true)
        } else {
            content
                .background(Look.capsule.opacity(quiet ? 0.7 : 0.9), in: shape)
                .background(.thinMaterial, in: shape)
        }
    }
}

/// The card's own sizes, from the approved mock-up and Sree's room for it: a 400 × 104 pt
/// card, bubbles at most 70% of its width with 18 pt corners, the chat 360 pt tall above it.
private enum CardInset {
    static let size = CGSize(width: 400, height: 104)
    static let buttonHeight: CGFloat = 26
    /// The card's width and the backdrop's room on either side.
    static let chatWidth: CGFloat = 448
    static let chatHeight: CGFloat = 360
    static let bubbleWidth: CGFloat = 280
    static let bubbleRadius: CGFloat = 18
    static let backdropRadius: CGFloat = 32
    static let backdropFeather: CGFloat = 12
    /// How far the backdrop runs past the column: three feathers, where it has faded to
    /// nothing, and as far as the panel's 520 pt leaves on either side of the chat.
    static let backdropSpread: CGFloat = 36
}
