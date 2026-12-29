import MorseCompanion
import MorseShell
import SwiftUI

/// Meeting notes in the bottom pill: his dot or a mark in its place, the words and what to press, and
/// him. In the notch the first and last sit beside the camera, with only `MeetRow` below it.
struct MeetFace: View {
    let meet: Pill.Meet
    let model: PillPanel.Model

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            mark
            if meet.opened { MeetRow(meet: meet, model: model) } else { small }
            PillCompanion(expression: meet.state.expression, reduceOverride: model.reduceOverride)
        }
        .foregroundStyle(Look.capsuleInk)
        .padding(.horizontal, meet.opened ? Look.Space.x16 : Look.Space.x12)
        .padding(.vertical, Look.Space.x4)
        .frame(minHeight: meet.opened ? 42 : 30)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var mark: some View {
        switch meet.state {
        case .offer: MorseDot()
        case .starting, .writing: WorkingDots()
        case .recording: RecordingDot()
        case .ready: PillBadge(badge: .done)
        case .failed: PillBadge(badge: .problem)
        }
    }

    @ViewBuilder private var small: some View {
        switch meet.state {
        case .recording(let since, let voice): MeetClock(since: since, voice: voice, words: meet.words)
        case .offer: Text("Take notes?").font(Look.callout).fixedSize()
        case .starting, .writing, .ready, .failed: EmptyView()
        }
    }
}

/// His dot while a meeting is recorded: red, with a ring, so its shape says so too and it isn't taken for
/// the orange of a waiting agent.
struct RecordingDot: View {
    @Environment(\.pixelLength) private var pixel

    var body: some View {
        Circle().fill(Look.recordingDot).frame(width: Look.dotSize, height: Look.dotSize)
            .padding(Look.Space.x2)
            .overlay { Circle().strokeBorder(Look.recordingDot, lineWidth: 3 * pixel) }
            .accessibilityHidden(true)
    }
}

/// The words, and what to press.
struct MeetRow: View {
    let meet: Pill.Meet
    let model: PillPanel.Model

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            if case .recording(let since, let voice) = meet.state {
                // As without a meeting, a click on him opens the chat or starts dictation.
                Button(action: model.click) {
                    HStack(spacing: Look.Space.x6) {
                        Text(meet.words).font(Look.bodyMedium).fixedSize()
                        MeetClock(since: since, voice: voice, words: nil)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityHint(model.opensChat ? "Message Morse" : "Talk to Morse")
            } else {
                Text(verbatim: meet.words).font(Look.bodyMedium).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(meet.actions, id: \.self) { action in
                Button {
                    model.meet(action)
                } label: {
                    Text(action.title).font(Look.bodyMedium).fixedSize()
                        .litButton(action == meet.actions.last && action != .dismiss ? .ready : .press)
                        .contentShape(Capsule())
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// How long it's been, and a sign when the call can't hear the user.
private struct MeetClock: View {
    let since: Date
    let voice: Pill.Meet.Voice
    /// Read out where they aren't written.
    let words: String?

    var body: some View {
        HStack(spacing: Look.Space.x4) {
            if voice != .heard {
                Image(systemName: voice == .muted ? "mic.slash.fill" : "square.and.pencil").imageScale(.small)
                    .accessibilityHidden(true)
            }
            TimelineView(.periodic(from: since, by: 1)) { context in
                let seconds = max(0, Int(context.date.timeIntervalSince(since)))
                let tail = String(format: "%02d", seconds % 60), minutes = seconds / 60
                Text(
                    minutes < 60
                        ? "\(minutes):\(tail)" : "\(minutes / 60):\(String(format: "%02d", minutes % 60)):\(tail)"
                )
                .fixedSize()
            }
        }
        .font(Look.callout, tabular: true)
        .opacity(0.84)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(words ?? "Recording duration")
    }
}

extension Pill.Meet.State {
    var expression: CompanionExpression {
        switch self {
        case .starting, .writing: .thinking
        case .ready: .landed
        case .recording(_, .note): .listening
        case .offer, .recording, .failed: .rest
        }
    }
}
