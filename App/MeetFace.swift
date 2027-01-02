import MorseCompanion
import MorseShell
import SwiftUI

/// Meeting notes in the bottom pill: his dot or a mark in its place, the controls, and
/// him. In the notch the first and last sit beside the camera, with only `MeetRow` below it.
struct MeetFace: View {
    let meet: Pill.Meet
    let model: PillPanel.Model

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            if !recordingOpen { mark }
            if meet.opened { MeetRow(meet: meet, model: model) } else { small }
            if recordingOpen {
                MeetingCompanion(meet: meet, model: model, height: 13)
            } else {
                PillCompanion(expression: meet.state.expression, reduceOverride: model.reduceOverride)
            }
        }
        .foregroundStyle(Look.capsuleInk)
        .padding(.horizontal, meet.opened ? Look.Space.x16 : Look.Space.x12)
        .padding(.vertical, Look.Space.x4)
        .frame(minHeight: meet.opened ? 42 : 30)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: meet.opened ? .contain : .ignore)
        .accessibilityLabel(meet.words)
        .modifier(MeetActions(meet: meet, model: model))
    }

    private var recordingOpen: Bool {
        if case .recording = meet.state { return meet.opened }
        return false
    }

    @ViewBuilder private var mark: some View {
        switch meet.state {
        case .offer: PillBadge(badge: .question)
        case .starting, .writing: WorkingDots()
        case .recording(_, let voice): RecordingDot(voice: voice)
        case .ready: PillBadge(badge: .done)
        case .failed: PillBadge(badge: .problem)
        }
    }

    @ViewBuilder private var small: some View {
        switch meet.state {
        case .recording(let since, _): MeetClock(since: since)
        case .offer: Text("Take notes?").font(Look.callout).fixedSize()
        case .starting, .writing, .ready, .failed: EmptyView()
        }
    }
}

/// His dot while a meeting is recorded: red, with a ring, so its shape says so too and it isn't taken for
/// the orange of a waiting agent. Muted or saying a note, he wears that on the red instead, so where the
/// user's next words go is always there to see.
struct RecordingDot: View {
    var voice = Pill.Meet.Voice.heard
    @Environment(\.pixelLength) private var pixel

    var body: some View {
        Group {
            if voice == .heard {
                Circle().fill(Look.recordingDot).frame(width: Look.dotSize, height: Look.dotSize)
                    .padding(Look.Space.x2)
                    .overlay { Circle().strokeBorder(Look.recordingDot, lineWidth: 3 * pixel) }
            } else {
                Image(systemName: voice == .muted ? "mic.slash.fill" : "pencil")
                    .font(.system(size: 10, weight: .bold))  // guard-ok: fits an 18 pt badge
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(Look.recordingDot, in: Circle())
            }
        }
        .accessibilityHidden(true)
    }
}

/// A meeting is still recorded while the pill shows something else: the red dot stays, on its corner.
struct RecordingBehind: ViewModifier {
    let model: PillPanel.Model

    func body(content: Content) -> some View {
        content.overlay {
            if model.recordsBehind {
                GeometryReader { space in
                    // Where a round corner is halfway through its turn.
                    let inset = min(space.size.height / 2, PillShape.cardRadius) * 0.29
                    RecordingDot().background(.black, in: Circle())
                        .position(x: space.size.width - inset, y: inset)
                }
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("Recording the meeting")
            }
        }
    }
}

/// Small, meeting notes have no buttons to find, so VoiceOver gets them as actions.
struct MeetActions: ViewModifier {
    let meet: Pill.Meet?
    let model: PillPanel.Model

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if let meet, !meet.opened {
                ForEach(meet.actions, id: \.self) { action in Button(action.spoken) { model.meet(action) } }
            }
        }
    }
}

private extension Pill.MeetAction {
    var spoken: String {
        switch self {
        case .highlight: "Mark this moment"
        case .stop: "Stop recording the meeting"
        case .addNote: "Record a voice note"
        case .endNote: "Finish voice note"
        default: title
        }
    }
}

/// The same controls in the bottom pill and under the camera.
struct MeetRow: View {
    let meet: Pill.Meet
    let model: PillPanel.Model
    var inNotch = false

    var body: some View {
        HStack(spacing: inNotch ? Look.Space.x8 : Look.Space.x6) {
            if case .recording = meet.state {
                if !inNotch { RecordingStatus(meet: meet, model: model) }
            } else {
                Text(verbatim: meet.words).font(Look.bodyMedium).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: inNotch && !meet.actions.isEmpty ? .infinity : nil, alignment: .leading)
            }
            ForEach(meet.actions, id: \.self) { action in
                if action == .stop {
                    if inNotch {
                        Spacer(minLength: 0)
                    } else if case .recording(_, .heard) = meet.state {
                        // Reserve the voice-note slot so muting never moves Mark or Stop.
                        Color.clear.frame(width: Look.Space.x32, height: Look.Space.x32)
                    }
                }
                Button {
                    model.meet(action)
                } label: {
                    label(action).contentShape(Capsule())
                }
                .accessibilityLabel(action.spoken)
                .help(action.spoken)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func label(_ action: Pill.MeetAction) -> some View {
        switch action {
        case .highlight:
            if case .marked = meet.feedback {
                MeetingMark(meet: meet, model: model)
            } else {
                control("bookmark.fill")
            }
        case .quickNote:
            control(meet.feedback == .saved ? "checkmark.square" : "square.and.pencil")
        case .addNote: control("waveform")
        case .endNote: control("checkmark", primary: true)
        case .stop:
            icon("stop.fill").foregroundStyle(Look.recordingDot)
                .background(Circle().fill(Look.capsuleInk.opacity(0.1)))
        default:
            Text(action.title).font(Look.bodyMedium).fixedSize()
                .litButton(action == meet.primary ? .ready : meet.primary == nil ? .press : .still)
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(Look.bodyMedium)
            .frame(width: Look.Space.x32, height: Look.Space.x32)
    }

    @ViewBuilder private func control(_ name: String, primary: Bool = false) -> some View {
        if primary {
            icon(name).foregroundStyle(Look.capsule).background(Circle().fill(Look.capsuleInk))
        } else {
            icon(name).litInk(.press, else: Look.capsuleInk)
                .litGlass(Look.Space.x16, .press) { Circle().fill(Look.capsuleInk.opacity(0.16)) }
        }
    }
}

/// The dot stays next to elapsed time. A muted mic or voice note has its own slot.
struct RecordingStatus: View {
    let meet: Pill.Meet
    let model: PillPanel.Model

    var body: some View {
        if case .recording(let since, let voice) = meet.state {
            Button(action: model.click) {
                HStack(spacing: Look.Space.x4) {
                    RecordingDot()
                    MeetClock(since: since)
                        .frame(width: 46, alignment: .leading)
                    Group {
                        switch voice {
                        case .heard: Color.clear
                        case .muted: Image(systemName: "mic.slash.fill")
                        case .note: Image(systemName: "pencil")
                        }
                    }
                    .font(Look.caption)
                    .frame(width: Look.Space.x12, height: Look.Space.x16)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(meet.words). Talk to Morse")
            .accessibilityHint("Talk to Morse")
        }
    }
}

/// How long it's been.
private struct MeetClock: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { context in
            let seconds = max(0, Int(context.date.timeIntervalSince(since)))
            let tail = String(format: "%02d", seconds % 60), minutes = seconds / 60
            let duration =
                minutes < 60
                ? "\(minutes):\(tail)" : "\(minutes / 60):\(String(format: "%02d", minutes % 60)):\(tail)"
            Text(duration).lineLimit(1).minimumScaleFactor(0.72)
                .accessibilityLabel("Recording duration")
                .accessibilityValue(Text(duration))
        }
        .font(Look.callout, tabular: true)
        .opacity(0.84)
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
