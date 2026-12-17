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
        Group {
            if ChatLook.current == .card {
                ComposeRow(field: field, mic: mic, send: sendButton)
            } else {
                stacked
            }
        }
        .environment(\.colorScheme, .dark)
        .onExitCommand(perform: model.close)
        .onAppear { focused = true }
        .contextMenu {
            if !model.chat.isEmpty {
                Button("Clear Chat", role: .destructive, action: model.clearChat)
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 0) {
            field
            Spacer(minLength: Look.Space.x8)
            HStack(spacing: Look.Space.x8) {
                mic
                Spacer(minLength: 0)
                sendButton
            }
            .font(Look.callout)
            .lineLimit(1)
        }
        .padding(.leading, Look.Space.x20)
        .padding(.trailing, Look.Space.x16)
        .padding(.top, Look.Space.x16)
        .padding(.bottom, Look.Space.x12)
        .frame(width: CardInset.size.width, height: CardInset.size.height)
    }

    private var field: some View {
        TextField("Message Morse…", text: $model.draft)
            .textFieldStyle(.plain)
            .font(Look.reading)
            .foregroundStyle(Look.capsuleInk)
            .focused($focused)
            .onSubmit(send)
            .accessibilityLabel("Message Morse")
    }

    private var sendButton: some View {
        Button("Send ⏎", action: send)
            .buttonStyle(CardButton(prominent: true))
            .disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
/// into one once the run ends (but for any step a countdown let through). Behind it a haze
/// (`ChatHaze`) blurs what's underneath, fully up to the newest exchange and less and less
/// above it; older turns fade and blur out on the same curve (`HazeRamp`), so a bubble where
/// the haze is half gone is half gone too, and both end at the top edge. The newest exchange
/// is always whole.
struct ChatBubbles: View {
    let turns: [Chat.Turn]
    /// The card is open: a folded run's chip opens on click.
    let interactive: Bool
    @State private var unfolded: Set<String> = []
    /// Where the newest exchange starts, from the chat's top: the haze is full from there down.
    @State private var newestTop = CardInset.chatHeight
    @Environment(\.solidAssistantControls) private var solid

    private var ramp: HazeRamp { HazeRamp(height: max(newestTop - Look.Space.x8, CardInset.shortestRamp)) }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: Look.Space.x24) {
                ForEach(Array(turns.enumerated()), id: \.element.id) { index, turn in
                    TurnView(turn: turn, unfolded: unfolded.contains(turn.id), ramp: ramp) {
                        if unfolded.contains(turn.id) { unfolded.remove(turn.id) } else { unfolded.insert(turn.id) }
                    }
                    .onGeometryChange(for: CGFloat.self) {
                        $0.frame(in: .named(CardInset.space)).minY
                    } action: {
                        if index == turns.count - 1 { newestTop = $0 }
                    }
                }
            }
            .frame(width: ChatLook.current == .card ? ChatCardGlass.textWidth : CardInset.size.width)
            .padding(.horizontal, Look.Space.x24)
            .padding(.vertical, Look.Space.x16)
        }
        .frame(width: CardInset.chatWidth, height: CardInset.chatHeight, alignment: .bottom)
        .coordinateSpace(.named(CardInset.space))
        // Older turns fade on the haze's curve, gone at the top edge. The mask reaches past
        // the sides and under the card, so the bubbles' shadows run out softly there too.
        .mask {
            LinearGradient(stops: ramp.stops(over: CardInset.chatHeight), startPoint: .top, endPoint: .bottom)
                .padding(.horizontal, -CardInset.shadowRoom)
                .padding(.bottom, -CardInset.shadowRoom)
        }
        .background(alignment: .top) {
            if !solid { behind.allowsHitTesting(false).accessibilityHidden(true) }
        }
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(interactive)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conversation with Morse")
    }

    /// What's under the conversation and the card (`ChatLook`).
    @ViewBuilder private var behind: some View {
        switch ChatLook.current {
        case .haze where HazeLayer.strength > 0:
            // From the chat's top down past the card, as wide as the panel.
            let size = CGSize(width: PillPanel.size.width, height: CardInset.chatHeight + CardInset.hazeBelow)
            ChatHaze(size: size, ramp: ramp).frame(width: size.width, height: size.height)
        case .sheet:
            // As wide as the panel: 60 pt of room on either side of the card and the bubbles.
            let size = CGSize(width: PillPanel.size.width, height: CardInset.chatHeight + CardInset.sheetBelow)
            ChatGlassSheet(size: size)
        default:
            EmptyView()
        }
    }
}

/// One request: its day's label where the day changes, what you asked, the steps, the reply.
private struct TurnView: View {
    let turn: Chat.Turn
    let unfolded: Bool
    let ramp: HazeRamp
    let toggle: () -> Void

    var body: some View {
        VStack(spacing: Look.Space.x8) {
            if let day = turn.day {
                Text(day)
                    .font(Look.detailLabel)
                    .foregroundStyle(Look.capsuleInk.opacity(0.85))
                    .padding(.horizontal, Look.Space.x8)
                    .padding(.vertical, Look.Space.x2)
                    .pillGlass(in: Capsule(), quiet: true)
                    .hazeBlur(ramp)
                    .padding(.bottom, Look.Space.x8)
            }
            Bubble(text: turn.request, morse: false)
                .hazeBlur(ramp)
                .frame(maxWidth: .infinity, alignment: .trailing)
            steps.hazeBlur(ramp).frame(maxWidth: .infinity, alignment: .leading)
            if let reply = turn.reply {
                Bubble(text: reply, morse: true)
                    .hazeBlur(ramp)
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
        .pillGlass(in: Capsule(), quiet: true)
    }
}

/// What you asked, or what Morse replied.
private struct Bubble: View {
    let text: String
    let morse: Bool

    var body: some View {
        if ChatLook.current == .card { carded } else { bubble }
    }

    /// In the glass card: Morse's words as plain text, yours as a small quiet pill.
    @ViewBuilder private var carded: some View {
        if morse {
            Text(text)
                .font(Look.reading)
                .foregroundStyle(Look.capsuleInk)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(text)
                .font(Look.callout)
                .foregroundStyle(Look.capsuleInk.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Look.Space.x12)
                .padding(.vertical, Look.Space.x6)
                .background(
                    Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous)
                )
                .frame(maxWidth: CardInset.bubbleWidth, alignment: .trailing)
        }
    }

    private var bubble: some View {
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

extension View {
    /// The pill's dark glass on another shape: the chat's bubbles, tinted darker than the pill
    /// so their words read over a busy page with nothing behind them. `quiet`: a lighter
    /// tint, for what should recede (steps, the day).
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
        } else if ChatLook.current == .card {
            // Inside the glass card: no glass of its own, a faint fill.
            content.background(Color.white.opacity(quiet ? 0.08 : 0.1), in: shape)
        } else if #available(macOS 26, *), ChatLook.current.glassBubbles {
            // Only a light dark tint, so the glass's own blur is what shows.
            let tint = Color.black.opacity(quiet ? 0.2 : 0.3)
            content
                .glassEffect((ChatLook.current == .clear ? Glass.clear : .regular).tint(tint), in: shape)
                .environment(\.appearsActive, true)
        } else if #available(macOS 26, *) {
            content
                .background(Color.black.opacity(quiet ? 0.64 : 0.78), in: shape.inset(by: 1))
                .glassEffect(.regular, in: shape)
                .environment(\.appearsActive, true)
        } else {
            content
                .background(Look.capsule.opacity(quiet ? 0.8 : 0.95), in: shape)
                .background(.thinMaterial, in: shape)
        }
    }
}

/// The card's own sizes, from the approved mock-up and Sree's room for it: a 400 × 104 pt
/// card, bubbles at most 70% of its width with 18 pt corners, the chat 360 pt tall above it.
private enum CardInset {
    static let size = CGSize(width: 400, height: 104)
    static let buttonHeight: CGFloat = 26
    /// The card's width and room on either side for the bubbles' shadows.
    static let chatWidth: CGFloat = 448
    static let chatHeight: CGFloat = 360
    /// How much a turn is blurred where the haze has gone.
    static let fadeBlur: CGFloat = 6
    /// The least room the fade gets above a newest exchange too tall to leave more.
    static let shortestRamp: CGFloat = 72
    /// How far the haze runs below the chat: under the card, to the panel's bottom.
    static let hazeBelow: CGFloat = 4 + 104 + Pill.shadowRoom
    /// How far the glass sheet runs below the chat: under the card, to the panel's bottom
    /// edge, so the blur starts at the very bottom.
    static let sheetBelow: CGFloat = 4 + 104 + Pill.shadowRoom
    static let space = "chat"
    static let bubbleWidth: CGFloat = 280
    static let bubbleRadius: CGFloat = 18
    /// How far the fade's mask runs past the column, so no shadow is cut: as far as the
    /// panel's 520 pt leaves on either side of the chat.
    static let shadowRoom: CGFloat = 36
}

extension View {
    /// Blurred as much as the haze behind it has gone, at the middle of where it sits: worked
    /// out at layout, so nothing redraws per frame.
    fileprivate func hazeBlur(_ ramp: HazeRamp) -> some View {
        let most = ChatLook.current.glassBubbles ? 0 : CardInset.fadeBlur
        return visualEffect { content, place in
            content.blur(radius: (1 - ramp.strength(place.frame(in: .named(CardInset.space)).midY)) * most)
        }
    }
}
