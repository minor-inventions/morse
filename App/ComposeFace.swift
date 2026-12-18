import MorseShell
import SwiftUI

/// The pill, clicked open: the bottom of the chat's card, a field to write a request in, after
/// Siri's. Empty, a round mic sits beside the field to dictate one into it (or the dictation
/// key); with words in it, a round send arrow takes the mic's place inside the field. Return
/// sends it to the assistant like a spoken one; Esc closes the card. Right-click clears the
/// chat. No accent color: the caret is white, the arrow dark on a white circle.
struct ComposeFace: View {
    let compose: Pill.Compose
    @Bindable var model: PillPanel.Model
    @FocusState private var focused: Bool

    private var draft: String { model.draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            if model.editor.late {
                Text(
                    model.replyTo == nil
                        ? "Task ended. Send again as a new request." : "Task ended. Clear this draft to reply here."
                )
                .font(Look.callout)
                .foregroundStyle(Look.capsuleInk)
            }
            composer
        }
    }

    private var composer: some View {
        HStack(spacing: Look.Space.x8) {
            HStack(spacing: Look.Space.x8) {
                field
                if !draft.isEmpty && compose == .ready { sendButton }
            }
            .padding(.leading, Look.Space.x16)
            .padding(.trailing, draft.isEmpty ? Look.Space.x16 : Look.Space.x4)
            .frame(height: ComposeInset.field)
            .modifier(ComposerSurface())
            if draft.isEmpty || compose != .ready { mic.disabled(compose == .working) }
        }
        .padding(.horizontal, Look.Space.x12)
        .frame(width: ChatCardGlass.width, height: ComposeInset.height)
        .environment(\.colorScheme, .dark)
        .onExitCommand(perform: model.close)
        .onAppear { focused = true }
        .contextMenu {
            if !model.chat.isEmpty {
                Button("Clear Chat", role: .destructive, action: model.clearChat)
            }
        }
    }

    private var field: some View {
        let prompt = Text(model.replyTo == nil ? "Message Morse…" : "Reply to Morse…")
            .foregroundStyle(Look.capsuleInk.opacity(0.88))
        return TextField("Message Morse", text: $model.draft, prompt: prompt)
            .textFieldStyle(.plain)
            .font(Look.reading)
            .foregroundStyle(Look.capsuleInk)
            .tint(Look.capsuleInk)
            .focused($focused)
            .onSubmit(send)
            .accessibilityLabel(model.replyTo == nil ? "Message Morse" : "Reply to Morse")
    }

    private var sendButton: some View {
        Button(action: send) {
            Image(systemName: "arrow.up")
                .font(Look.calloutBold)
                .foregroundStyle(Look.capsule)
                .frame(width: ComposeInset.send, height: ComposeInset.send)
                .background(Look.capsuleInk, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Send")
    }

    /// Dictates into the card, hands-free: click to start, click again to finish.
    private var mic: some View {
        Button(action: model.dictate) {
            Image(systemName: micSymbol)
                .font(Look.callout)
                .foregroundStyle(compose == .listening ? Look.recording : Look.capsuleInk.opacity(0.85))
                .frame(width: ComposeInset.field, height: ComposeInset.field)
                .modifier(ComposerSurface())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(compose == .listening ? "Finish dictating" : "Dictate")
        .help(model.dictationKey.isEmpty ? "Dictate" : "Dictate (\(model.dictationKey))")
    }

    private var micSymbol: String {
        switch compose {
        case .ready: "mic.fill"
        case .listening: "waveform"
        case .working: "ellipsis"
        }
    }

    private func send() {
        guard compose == .ready, !draft.isEmpty else { return }
        model.send(draft)
    }
}

/// Shade just the controls, leaving the refracted edge visible below them.
/// The mic is square, so the same capsule gives it a circular outline.
private struct ComposerSurface: ViewModifier {
    @Environment(\.solidAssistantControls) private var solid

    func body(content: Content) -> some View {
        content
            .background(Look.capsuleInk.opacity(solid ? 0.16 : 0.08), in: Capsule())
            .background(Color.black.opacity(solid ? 0 : 0.62), in: Capsule())
            .overlay(Capsule().strokeBorder(Look.capsuleInk.opacity(0.26), lineWidth: 0.75))
    }
}

/// The composer's sizes: a 36 pt field and mic, a 28 pt send arrow, in a 60 pt row.
private enum ComposeInset {
    static let field: CGFloat = 36
    static let send: CGFloat = 28
    static let height: CGFloat = 60
}
