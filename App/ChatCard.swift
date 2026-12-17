import MorseCore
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
                .font(Look.body)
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
        }
        .padding(.leading, CardInset.leading)
        .padding(.trailing, Look.Space.x12)
        .padding(.top, Look.Space.x12)
        .padding(.bottom, CardInset.bottom)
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
            .padding(.horizontal, CardInset.button)
            .frame(height: CardInset.buttonHeight)
            .background(
                prominent ? AnyShapeStyle(Look.accent) : AnyShapeStyle(Color.white.opacity(0.12)), in: Capsule()
            )
            .contentShape(Capsule())
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(enabled ? 1 : 0.5)
    }
}

/// The conversation above the card: separate glass bubbles (you on the right, Morse on the
/// left, the steps it took as small chips), the oldest fading out at the top.
struct ChatBubbles: View {
    let lines: [Chat.Line]

    var body: some View {
        VStack(spacing: CardInset.between) {
            Spacer(minLength: 0)
            ForEach(lines) { line in
                Bubble(line: line)
                    .frame(maxWidth: .infinity, alignment: alignment(line.kind))
            }
        }
        .frame(width: CardInset.chatWidth, height: CardInset.chatHeight, alignment: .bottom)
        .clipped()
        // The top 40% fades out, so the conversation reads as going back in time.
        .mask(
            LinearGradient(
                stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.4)], startPoint: .top,
                endPoint: .bottom)
        )
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conversation with Morse")
    }

    private func alignment(_ kind: Chat.Line.Kind) -> Alignment {
        switch kind {
        case .you: .trailing
        case .day: .center
        case .morse, .step: .leading
        }
    }
}

private struct Bubble: View {
    let line: Chat.Line

    var body: some View {
        switch line.kind {
        case .day:
            Text(line.text)
                .font(Look.caption)
                .foregroundStyle(Look.capsuleInk.opacity(0.75))
                .padding(.horizontal, Look.Space.x8)
                .padding(.vertical, Look.Space.x2)
                .pillGlass(in: Capsule())
        case .step:
            Label(line.text, systemImage: "checkmark")
                .font(Look.callout)
                .foregroundStyle(Look.capsuleInk.opacity(0.8))
                .lineLimit(1)
                .padding(.horizontal, Look.Space.x8)
                .padding(.vertical, Look.Space.x4)
                .pillGlass(in: Capsule())
        case .you, .morse:
            VStack(alignment: .leading, spacing: 0) {
                if line.kind == .morse {
                    Text("Morse").font(Look.caption).foregroundStyle(Look.accentText)
                }
                Text(line.text)
                    .font(Look.body)
                    .foregroundStyle(Look.capsuleInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, CardInset.bubble)
            .padding(.vertical, Look.Space.x8)
            // The glass hugs the words; the frame only caps how wide a bubble gets.
            .pillGlass(in: RoundedRectangle(cornerRadius: CardInset.bubbleRadius, style: .continuous))
            .frame(maxWidth: CardInset.bubbleWidth, alignment: line.kind == .you ? .trailing : .leading)
        }
    }
}

extension View {
    /// The pill's dark glass on another shape: the chat's bubbles.
    func pillGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(PillGlass(shape: shape))
    }
}

private struct PillGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.solidAssistantControls) private var solid

    func body(content: Content) -> some View {
        if solid {
            content.background(Look.capsule, in: shape)
        } else if #available(macOS 26, *) {
            content
                .background(Color.black.opacity(0.58), in: shape.inset(by: 1))
                .glassEffect(.regular, in: shape)
                .environment(\.appearsActive, true)
        } else {
            content
                .background(Look.capsule.opacity(0.9), in: shape)
                .background(.thinMaterial, in: shape)
        }
    }
}

/// The card's own sizes and insets, from the approved mock-up (a 400 × 92 pt card, 18 pt
/// bubbles, the chat 300 pt tall above it).
private enum CardInset {
    static let size = CGSize(width: 400, height: 92)
    static let leading: CGFloat = 16
    static let bottom: CGFloat = 10
    static let button: CGFloat = 11
    static let buttonHeight: CGFloat = 24
    static let chatWidth: CGFloat = 420
    static let chatHeight: CGFloat = 300
    static let between: CGFloat = 7
    static let bubble: CGFloat = 13
    static let bubbleWidth: CGFloat = 330
    static let bubbleRadius: CGFloat = 18
}
