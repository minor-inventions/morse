import MorseShell
import SwiftUI

/// A single writing surface. The action stays anchored as the draft grows upward.
struct ComposeFace: View {
    let compose: Pill.Compose
    @Bindable var model: PillPanel.Model
    @FocusState private var focused: Bool

    @Environment(\.solidAssistantControls) private var solid
    @Environment(\.accessibilityReduceMotion) private var reduced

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
        let shape = RoundedRectangle(cornerRadius: ComposeInset.height / 2, style: .continuous)
        return HStack(alignment: .bottom, spacing: Look.Space.x8) {
            field
                .frame(minHeight: ComposeInset.action)
                .opacity(compose == .listening ? 0 : 1)
                .overlay {
                    if compose == .listening { VoiceTrace(levels: model.levels) }
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                    model.composerGrowth = max(0, height - ComposeInset.action)
                }
            action
        }
        .padding(.leading, Look.Space.x16)
        .padding([.trailing, .vertical], Look.Space.x6)
        .background {
            shape.fill(Look.capsule)
            shape.fill(
                LinearGradient(
                    colors: [Look.capsuleInk.opacity(0.14), Look.capsuleInk.opacity(0.105)],
                    startPoint: .top, endPoint: .bottom))
        }
        .overlay {
            shape.strokeBorder(Look.capsuleInk.opacity(solid ? 0.65 : focused ? 0.3 : 0.18), lineWidth: 1)
        }
        .padding(.horizontal, Look.Space.x12)
        .padding(.bottom, Look.Space.x12)
        .frame(width: ChatCardGlass.width)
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
            .foregroundStyle(Look.capsuleInk.opacity(0.82))
        return TextField("Message Morse", text: $model.draft, prompt: prompt, axis: .vertical)
            .lineLimit(1...5)
            .clipped()
            .textFieldStyle(.plain)
            .font(Look.reading)
            .foregroundStyle(Look.capsuleInk)
            .tint(Look.capsuleInk)
            .focused($focused)
            .onKeyPress(keys: [.return], phases: .down) { key in
                guard !key.modifiers.contains(.shift) else { return .ignored }
                send()
                return .handled
            }
            .accessibilityLabel(model.replyTo == nil ? "Message Morse" : "Reply to Morse")
    }

    private var action: some View {
        let sending = compose == .ready && !draft.isEmpty
        let listening = compose == .listening
        let label = sending ? "Send" : listening ? "Finish dictating" : compose == .working ? "Transcribing" : "Dictate"
        return Button {
            if sending { send() } else { model.dictate() }
        } label: {
            Image(
                systemName: sending
                    ? "arrow.up" : listening ? "stop.fill" : compose == .working ? "ellipsis" : "waveform"
            )
            .font(Look.readingMedium)
            .foregroundStyle(Look.capsule)
            .frame(width: ComposeInset.action, height: ComposeInset.action)
            .background(Look.capsuleInk, in: Circle())
            .contentShape(Circle())
            .contentTransition(reduced ? .identity : .opacity)
            .animation(reduced ? nil : .easeOut(duration: 0.16), value: label)
        }
        .buttonStyle(.plain)
        .disabled(compose == .working)
        .accessibilityLabel(label)
        .help(label == "Dictate" && !model.dictationKey.isEmpty ? "Dictate (\(model.dictationKey))" : label)
    }

    private func send() {
        guard compose == .ready, !draft.isEmpty else { return }
        model.send(draft)
    }
}

private enum ComposeInset {
    static let action: CGFloat = 38
    static let height = action + 2 * Look.Space.x6
}

/// Interpolate the existing microphone samples across the field. No additional audio capture.
private struct VoiceTrace: View {
    let levels: [Double]
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Canvas { context, size in
            guard levels.count > 1 else { return }
            let count = max(2, Int(size.width / 5))
            for i in 0..<count {
                let t = Double(i) / Double(count - 1)
                let position = t * Double(levels.count - 1)
                let j = min(Int(position), levels.count - 2)
                let level =
                    reduced ? levels.last ?? 0 : levels[j] + (levels[j + 1] - levels[j]) * (position - Double(j))
                let h = 3 + min(1, max(0, level)) * 24 * sin(.pi * t)
                let rect = CGRect(x: t * (size.width - 2), y: (size.height - h) / 2, width: 2, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: rect.width / 2), with: .color(Look.capsuleInk))
            }
        }
        .allowsHitTesting(false)
        .accessibilityLabel("Listening")
    }
}
