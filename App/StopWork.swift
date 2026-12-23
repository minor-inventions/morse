import MorseShell
import SwiftUI

extension Chat.Stop {
    var inComposer: Bool { kind == .reply || kind == .drawing }
}

struct StopWork: View {
    let stop: Chat.Stop
    let model: PillPanel.Model

    private var label: String {
        switch stop.kind {
        case .reply: "Stop reply"
        case .drawing: "Stop drawing"
        case .edit: "Stop edit"
        case .task: "Stop"
        }
    }

    var body: some View {
        Button {
            model.stopTask(stop.id)
        } label: {
            if stop.inComposer {
                Image(systemName: "stop.fill")
                    .font(Look.body)
                    .litInk(.ready, else: Look.capsule)
                    .frame(width: ComposeInset.action, height: ComposeInset.action)
                    .litGlass(ComposeInset.action / 2, .ready) { Circle().fill(Look.capsuleInk) }
            } else {
                Label(label, systemImage: "stop.fill")
                    .font(Look.detailLabel)
                    .litInk(.press, else: Look.capsuleInk)
                    .padding(.horizontal, Look.Space.x12)
                    .padding(.vertical, Look.Space.x8)
                    .litGlass(16, .press) { Capsule().fill(Look.capsule) }
                    .fixedSize()
            }
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(stop.pending)
        .accessibilityLabel(label)
        .help(label)
    }
}

struct WorkStrip: View {
    let stop: Chat.Stop
    let model: PillPanel.Model

    private func title(_ message: Chat.Message?) -> String {
        if stop.pending { return "Stopping…" }
        if stop.kind == .edit { return "Editing drawing…" }
        if message?.typingIndex != nil { return "Typing…" }
        if let message, message.state != .saying { return message.text }
        return "Working…"
    }

    var body: some View {
        let turn = model.chat.last
        let message = turn?.message(during: model.chatPill)
        HStack(spacing: Look.Space.x8) {
            HStack(spacing: Look.Space.x4) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .frame(width: index == 1 ? Look.Space.x12 : Look.Space.x4, height: Look.Space.x4)
                }
            }.litInk(.alive, else: Look.capsuleInk).accessibilityHidden(true)
            Text(title(message)).font(Look.callout).foregroundStyle(Look.capsuleInk)
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if stop.kind == .task, let turn, turn.live, let segment = turn.segments(above: message).last,
                !segment.steps.isEmpty
            {
                ChatActivity(
                    turn: turn, segment: segment, index: turn.corrections.count,
                    progress: message, status: nil, model: model
                ).disclosure
            }
            StopWork(stop: stop, model: model)
        }
        .padding(.leading, Look.Space.x16)
        .padding(.trailing, Look.Space.x8)
        .padding(.top, Look.Space.x6)
    }
}
