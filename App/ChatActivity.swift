import MorseDo
import MorseShell
import SwiftUI

/// Each correction owns its own disclosure. The live action stays below the history.
struct ChatActivity: View {
    let turn: Chat.Turn
    let segment: Chat.Turn.Segment
    let index: Int
    let progress: Chat.Message?
    let status: Chat.Turn.Status?
    let model: PillPanel.Model

    private var id: Chat.StepID { .init(turn: turn.id, index: index) }
    private var open: Bool { model.canExpand && model.expansion.showsTimeline(id, steps: segment.steps.indices) }

    var body: some View {
        let steps = segment.steps
        let singleTyping = turn.live && steps.count == 1 && turn.fullTyping[steps.startIndex] != nil && progress == nil
        let inline = progress != nil && progress?.state != .saying
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            ForEach(open || singleTyping ? Array(steps.indices) : (turn.live ? segment.riskyIndices : []), id: \.self) {
                offset in
                if let full = turn.fullTyping[offset] {
                    ChatTypingStep(id: .init(turn: turn.id, index: offset), full: full, live: false, model: model) {
                        text, expanded in
                        step(text, risky: false, expanded: expanded)
                    }
                } else {
                    let target = StepWords.countdownTarget(steps[offset])
                    step(
                        target.map { $0 == "Send" ? "Send" : "Countdown · \($0)" } ?? steps[offset],
                        risky: target != nil, expanded: true)
                }
            }
            let docked =
                turn.live && model.composing && model.stopControl?.kind == .task && index == turn.corrections.count
            HStack(alignment: .top, spacing: Look.Space.x8) {
                if inline, let progress, !docked || progress.typingIndex != nil {
                    ChatSignal(state: progress.state, reduced: reduced).frame(height: Look.Space.x20)
                    MessageRow(turn: turn, message: progress, model: model)
                }
                if !steps.isEmpty && !singleTyping && !docked {
                    disclosure.layoutPriority(1)
                } else if let status {
                    ActivityLabel(status: status, targets: []).fixedSize()
                    if model.composing, let recovery = model.recovery, recovery.kind == .reply,
                        String(recovery.entry) == turn.id
                    {
                        RecoveryActions(recovery: recovery, model: model)
                    }
                }
            }
            // Reserve the disclosure height before the first step so the transcript stays put.
            .frame(minHeight: inline && !docked ? Look.Space.x24 : nil, alignment: .top)
            if let progress, !inline {
                MessageRow(turn: turn, message: progress, model: model)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @Environment(\.accessibilityReduceMotion) private var systemReduced
    private var reduced: Bool { systemReduced || model.reduceOverride == true }
    var disclosure: some View {
        Button {
            withAnimation(reduced ? nil : .easeOut(duration: 0.16)) {
                model.expansion.toggleTimeline(id, steps: segment.steps.indices)
            }
        } label: {
            HStack(spacing: Look.Space.x4) {
                if !turn.live {
                    ActivityLabel(status: status, targets: segment.countdownLabels)
                    Spacer(minLength: Look.Space.x8)
                }
                Text(Chat.folded(segment.steps.count)).fixedSize()
                if model.canExpand { Image(systemName: open ? "chevron.down" : "chevron.right") }
            }
            .foregroundStyle(Look.capsuleInk.opacity(0.76))
            .font(Look.detailLabel)
            .padding(.vertical, Look.Space.x4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(!model.canExpand)
        .accessibilityHint(open ? "Hide steps" : "Show steps")
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: TypingAreas.self, value: [geometry.frame(in: .named("chatViewport"))])
            }
        }
    }

    private func step(_ text: String, risky: Bool, expanded: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Look.Space.x8) {
            Image(systemName: risky ? (text == "Send" ? "paperplane" : "timer") : "checkmark")
                .foregroundStyle(Look.capsuleInk.opacity(0.62))
                .frame(width: CardInset.chipIcon)
            Text(text).lineLimit(expanded ? nil : 1).fixedSize(horizontal: false, vertical: true)
        }
        .font(Look.detailLabel)
        .foregroundStyle(Look.capsuleInk.opacity(0.78))
        .padding(.vertical, Look.Space.x4)
        .background(alignment: .bottomLeading) {
            if open {
                Rectangle().fill(Look.capsuleInk.opacity(0.24))
                    .frame(width: 1, height: Look.Space.x8)
                    .offset(x: CardInset.chipIcon / 2, y: Look.Space.x6)
            }
        }
    }
}

struct ActivityLabel: View {
    let status: Chat.Turn.Status?
    let targets: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            switch status {
            case .failed:
                Label("Task failed", systemImage: "exclamationmark.circle").foregroundStyle(Lit.Tone.trouble.ink)
            case .stopped: Label("Stopped", systemImage: "stop.circle")
            case .waiting:
                Label("Waiting for your reply", systemImage: "questionmark.circle").foregroundStyle(Look.capsuleInk)
            case nil: if targets.isEmpty { Label("Activity", systemImage: "list.bullet") }
            }
            ForEach(targets.indices, id: \.self) { i in
                if targets[i] == "Send" {
                    Label("Send", systemImage: "paperplane")
                } else {
                    Label("\(targets[i]) after countdown", systemImage: "timer")
                }
            }
        }
        .font(Look.detailLabel)
        .foregroundStyle(Look.capsuleInk.opacity(0.76))
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The mark is still while light travels across the action text.
private struct ChatSignal: View {
    let state: Chat.Message.State
    let reduced: Bool

    var body: some View {
        let period: Double = state == .waiting ? 3.6 : 1.9
        let pulse = !reduced && (state == .thinking || state == .waiting)
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !pulse)) { context in
            HStack(spacing: Look.Space.x4) {
                ForEach(0..<3, id: \.self) { index in
                    let time = context.date.timeIntervalSinceReferenceDate - Double(index) * period / 10
                    let phase = time.truncatingRemainder(dividingBy: period) / period
                    let glow = sin(.pi * min(1, phase / 0.65))
                    Capsule()
                        .fill(CardVoices.morseInk.opacity(pulse ? 0.46 + 0.54 * glow * glow : 0.86))
                        .frame(width: index == 1 ? Look.Space.x12 : Look.Space.x4, height: Look.Space.x4)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
