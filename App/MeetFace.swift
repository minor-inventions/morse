import MorseCompanion
import MorseShell
import SwiftUI

/// Meeting notes in the bottom pill: his dot or a mark in its place, the controls, and
/// him. In the notch the first and last sit beside the camera, with only `MeetRow` below it.
struct MeetFace: View {
    let meet: Pill.Meet
    let model: PillPanel.Model

    var body: some View {
        VStack(spacing: 0) {
            if recordingOpen && meet.panel != .compact {
                MeetingControlsDetail(meet: meet, model: model)
                    .frame(width: 286)
                Divider().overlay(Look.capsuleInk.opacity(0.16))
                    .frame(width: 286)
            }
            HStack(spacing: Look.Space.x8) {
                if recordingOpen {
                    RecordingStatus(meet: meet, model: model)
                    MeetRow(meet: meet, model: model)
                    MeetingCompanion(meet: meet, model: model, height: 13)
                } else {
                    mark
                    if meet.opened { MeetRow(meet: meet, model: model) } else { small }
                    PillCompanion(expression: meet.state.expression, reduceOverride: model.reduceOverride)
                }
            }
            .frame(height: recordingOpen ? 34 : nil)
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
        case .recording: RecordingDot()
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

/// The same ring identifies recording, whether or not voice notes are available.
struct RecordingDot: View {
    var stopping = false
    @Environment(\.pixelLength) private var pixel

    var body: some View {
        RoundedRectangle(cornerRadius: stopping ? Look.Space.x2 : Look.Space.x4)
            .fill(Look.recordingDot)
            .frame(width: Look.dotSize, height: Look.dotSize)
            .padding(Look.Space.x2)
            .overlay { Circle().strokeBorder(Look.recordingDot, lineWidth: 3 * pixel) }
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

struct MeetRow: View {
    let meet: Pill.Meet
    let model: PillPanel.Model
    var inNotch = false

    var body: some View {
        HStack(spacing: inNotch ? Look.Space.x2 : Look.Space.x4) {
            if case .recording = meet.state {
                capture(.highlight)
                capture(.quickNote)
            } else {
                Text(verbatim: meet.words).font(Look.bodyMedium).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: inNotch && !meet.actions.isEmpty ? .infinity : nil, alignment: .leading)
                ForEach(meet.actions, id: \.self) { action in
                    Button {
                        model.meet(action)
                    } label: {
                        Text(action.title).font(Look.bodyMedium).fixedSize()
                            .litButton(action == meet.primary ? .ready : meet.primary == nil ? .press : .still)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(meet.stopping)
    }

    private func capture(_ action: Pill.MeetAction) -> some View {
        let mark = action == .highlight
        let selected = !mark && meet.quick
        let label = selected ? "Close quick note" : action.spoken
        let side: CGFloat = inNotch ? 28 : 32
        return Button {
            model.meet(action)
        } label: {
            ZStack {
                if mark, case .marked = meet.feedback {
                    MeetingMark(meet: meet, model: model).scaleEffect(side / 32)
                } else {
                    Image(
                        systemName: mark ? "bookmark.fill" : meet.feedback == .saved ? "checkmark" : "square.and.pencil"
                    )
                    .font(Look.bodyMedium)
                    .frame(width: side, height: side)
                    .background(Look.capsuleInk.opacity(selected ? 0.17 : 0), in: Circle())
                }
            }
            .frame(width: side, height: side)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .help(label)
    }
}

struct RecordingStatus: View {
    let meet: Pill.Meet
    let model: PillPanel.Model
    @State private var hover = false

    var body: some View {
        if case .recording(let since, _) = meet.state {
            let reveal = hover && !meet.stopping
            Button {
                model.meet(.stop)
            } label: {
                HStack(spacing: Look.Space.x6) {
                    RecordingDot(stopping: reveal)
                    ZStack(alignment: .leading) {
                        MeetClock(since: since).opacity(reveal ? 0 : 1)
                        if reveal { Text("Stop").font(Look.callout).foregroundStyle(Look.recordingDot) }
                    }
                    .frame(width: 48, alignment: .leading)
                }
                .frame(height: Look.Space.x24)
                .padding(.horizontal, Look.Space.x6)
                .background(Look.recordingDot.opacity(reveal ? 0.16 : 0), in: Capsule())
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(meet.stopping)
            .onHover { hover = $0 }
            .accessibilityLabel("Stop recording the meeting")
            .help("Stop recording the meeting")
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

extension Pill.Meet {
    var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }
}
