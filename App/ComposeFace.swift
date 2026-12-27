import MorseShell
import SwiftUI

/// A single writing surface. The action stays anchored as the draft grows upward.
struct ComposeFace: View {
    let compose: Pill.Compose
    @Bindable var model: PillPanel.Model
    @FocusState private var focused: Bool

    @Environment(\.solidAssistantControls) private var solid
    @Environment(\.lit) private var lit
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var draft: String { model.draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ComposeInset.height / 2, style: .continuous)
        let ready = compose == .ready
        let visible = ready || !model.draft.isEmpty
        return VStack(spacing: Look.Space.x6) {
            if let revision = model.revisionDraft {
                HStack {
                    Image(systemName: "pencil").litInk(else: Look.capsuleInk)
                    Text(revision.saved.text.isEmpty ? "Editing request" : "Editing request · Draft saved")
                    Spacer()
                    Button("Cancel") { model.cancelRevision() }.buttonStyle(.plain)
                        .litInk(.press, else: Look.capsuleInk).disabled(!ready)
                }.font(Look.callout).foregroundStyle(Look.capsuleInk)
                    .padding(.horizontal, Look.Space.x16).padding(.top, Look.Space.x8)
            }
            if model.editor.late {
                Text(
                    model.replyTo == nil
                        ? "Draft kept. Send as a new request." : "Task ended. Clear this draft to reply here."
                )
                .font(Look.callout)
                .foregroundStyle(Look.capsuleInk)
            }
            if ready, let stop = model.stopControl {
                if stop.kind == .task {
                    WorkStrip(stop: stop, model: model)
                } else if stop.pending && stop.inComposer {
                    Text("Stopping…").font(Look.callout).foregroundStyle(Look.capsuleInk)
                }
            } else if let notice = model.visualStopNotice {
                Text(notice).font(Look.callout).foregroundStyle(Look.capsuleInk)
            }
            HStack(alignment: .bottom, spacing: Look.Space.x8) {
                field
                    // AppKit keeps the wrapping width it measured when editing began.
                    // Reserve both controls from the first keystroke through dictation.
                    .frame(width: ComposeInset.textWidth)
                    .frame(minHeight: ComposeInset.action)
                if ready {
                    if let stop = model.stopControl, stop.inComposer {
                        StopWork(stop: stop, model: model)
                    } else if draft.isEmpty {
                        Color.clear.frame(width: ComposeInset.action, height: ComposeInset.action)
                            .contentShape(Rectangle()).onTapGesture { focused = true }
                    } else {
                        Button(action: model.dictate) {
                            Image(systemName: "waveform").font(Look.readingMedium)
                                .foregroundStyle(Look.capsuleInk)
                                .frame(width: ComposeInset.action, height: ComposeInset.action)
                                .contentShape(Circle())
                        }.buttonStyle(.plain).accessibilityLabel("Dictate").help("Dictate into this draft")
                    }
                    action.disabled(model.stopControl?.pending == true || (cannotReply && !draft.isEmpty))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, Look.Space.x16)
            .padding([.trailing, .vertical], Look.Space.x6)
            .background { if ready { background(shape) } }
            .frame(height: visible ? nil : 0)
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
            if !ready {
                DictationControls(model: model, listening: compose == .listening)
                    .padding(Look.Space.x6)
                    .background { background(shape) }
            }
        }
        .background {
            if ready && (model.stopControl?.kind == .task || model.revisionDraft != nil) {
                RoundedRectangle(cornerRadius: ComposeInset.height / 2, style: .continuous)
                    .fill(Look.capsuleInk.opacity(0.08))
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            model.composerGrowth = max(0, height - ComposeInset.height)
            // A paste can scroll the one-line editor before AppKit applies its final height.
            if ready && focused && !draft.isEmpty {
                DispatchQueue.main.async { model.revealCaret() }
            }
        }
        .padding(.horizontal, Look.Space.x12)
        .padding(.bottom, Look.Space.x12)
        .frame(width: ChatCardGlass.width)
        .environment(\.colorScheme, .dark)
        .onExitCommand { if model.revisionDraft != nil { model.cancelRevision() } else { model.close() } }
        .onChange(of: model.revisionDraft) { focused = true }
        .onAppear { focused = true }
        .contextMenu {
            Button(model.isPrivate ? "End Private Chat" : "New Private Chat", action: model.togglePrivate)
                .disabled(model.stopControl != nil)
            if !model.chat.isEmpty {
                Button("Clear Chat", role: .destructive, action: model.clearChat)
            }
        }
    }

    private func background(_ shape: RoundedRectangle) -> some View {
        ZStack {
            if lit != nil {
                // A piece of the same glass, not a second material: a faint lift, lit a little more at the top,
                // with a hairline catching the light along its upper edge.
                shape.fill(
                    LinearGradient(
                        colors: [Look.capsuleInk.opacity(0.075), Look.capsuleInk.opacity(0.04)],
                        startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(Look.capsuleInk.opacity(focused ? 0.08 : 0.05), lineWidth: 1)
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Look.capsuleInk.opacity(0.10), .clear], startPoint: .top, endPoint: .center),
                    lineWidth: 1)
            } else {
                shape.fill(Look.capsule)
                shape.fill(
                    LinearGradient(
                        colors: [Look.capsuleInk.opacity(0.14), Look.capsuleInk.opacity(0.105)],
                        startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(Look.capsuleInk.opacity(solid ? 0.65 : focused ? 0.3 : 0.18), lineWidth: 1)
            }
        }
    }

    private var field: some View {
        let prompt = Text(
            model.replyTo != nil
                ? "Reply to Morse…" : model.isPrivate ? "Private chat, nothing is saved…" : "Message Morse…"
        )
        .foregroundStyle(Look.capsuleInk.opacity(0.82))
        return TextField("Message Morse", text: $model.draft, prompt: prompt, axis: .vertical)
            .lineLimit(1...5)
            .clipped()
            .textFieldStyle(.plain)
            .font(Look.reading)
            .foregroundStyle(Look.capsuleInk)
            .tint(Look.capsuleInk)
            .focused($focused)
            // AppKit can scroll before SwiftUI has grown the field after a multiline paste.
            .onChange(of: model.draft) {
                DispatchQueue.main.async { model.revealCaret() }
            }
            .onKeyPress(keys: [.return], phases: .down) { key in
                guard !key.modifiers.contains(.shift) else { return .ignored }
                send()
                return .handled
            }
            .accessibilityLabel(model.replyTo == nil ? "Message Morse" : "Reply to Morse")
    }

    private var cannotReply: Bool { model.stopControl != nil && model.replyTo == nil }

    private var action: some View {
        let sending = !draft.isEmpty
        let label = sending ? "Send" : "Dictate"
        return Button {
            if sending { send() } else { model.dictate() }
        } label: {
            Image(systemName: sending ? "arrow.up" : "waveform")
                .font(Look.readingMedium)
                // Quiet glass until there's something to send, and never brighter than the light around it.
                .litInk(sending ? .press : .still, else: Look.capsule)
                .frame(width: ComposeInset.action, height: ComposeInset.action)
                .litGlass(ComposeInset.action / 2, .still) { Circle().fill(Look.capsuleInk) }
                .contentShape(Circle())
                .contentTransition(reduced ? .identity : .opacity)
                .animation(reduced ? nil : .easeOut(duration: 0.16), value: label)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label == "Dictate" && !model.dictationKey.isEmpty ? "Dictate (\(model.dictationKey))" : label)
    }

    private func send() {
        guard compose == .ready, !draft.isEmpty, !cannotReply, model.stopControl?.pending != true else { return }
        model.send(draft)
    }
}

enum ComposeInset {
    static let action: CGFloat = 38
    static let textWidth =
        ChatCardGlass.width - 2 * Look.Space.x12 - Look.Space.x16 - Look.Space.x6
        - 2 * (action + Look.Space.x8)
    static let height = action + 2 * Look.Space.x6
}
