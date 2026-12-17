import MorseCore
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
                ComposeRow(
                    field: field, compose: compose,
                    hasText: !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    dictationKey: model.dictationKey, dictate: model.dictate, send: send)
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
