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
        let inline = progress?.state == .working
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
                    step(target.map { "Countdown · \($0)" } ?? steps[offset], risky: target != nil, expanded: true)
                }
            }
            HStack(alignment: .top, spacing: Look.Space.x8) {
                if inline, let progress {
                    indicator.padding(.top, Look.Space.x2)
                    MessageRow(turn: turn, message: progress, model: model)
                }
                if !steps.isEmpty && !singleTyping {
                    disclosure.layoutPriority(1)
                } else if let status {
                    ActivityLabel(status: status, targets: [])
                }
            }
            if let progress, !inline {
                MessageRow(turn: turn, message: progress, model: model)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @ViewBuilder private var indicator: some View {
        if reduced {
            Image(systemName: "ellipsis").foregroundStyle(CardVoices.morseInk)
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                Circle().trim(from: 0, to: 0.72)
                    .stroke(CardVoices.morseInk, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(
                        .degrees(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360))
            }
            .frame(width: CardInset.chipIcon, height: CardInset.chipIcon)
            .accessibilityHidden(true)
        }
    }

    private var disclosure: some View {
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
            Image(systemName: risky ? "timer" : "checkmark")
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

private struct ActivityLabel: View {
    let status: Chat.Turn.Status?
    let targets: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            switch status {
            case .failed: Label("Task failed", systemImage: "exclamationmark.circle").foregroundStyle(Look.danger)
            case .stopped: Label("Stopped", systemImage: "stop.circle")
            case .waiting:
                Label("Waiting for your reply", systemImage: "questionmark.circle").foregroundStyle(Look.warning)
            case nil: if targets.isEmpty { Label("Activity", systemImage: "list.bullet") }
            }
            ForEach(targets.indices, id: \.self) { i in
                Label("\(targets[i]) after countdown", systemImage: targets[i] == "Send" ? "paperplane" : "timer")
            }
        }
        .font(Look.detailLabel)
        .foregroundStyle(Look.capsuleInk.opacity(0.76))
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
