import MorseShell
import SwiftUI

/// What there is to read or click under the camera. The notch's edge uncovers it on the way
/// down, so it's laid out at its final size from the start.
struct NotchWords: View {
    let face: NotchFace
    let model: PillPanel.Model
    let camera: CGSize
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch face {
            case .resting, .listening, .handsFree, .pasted, .locked(_, explains: false),
                .assistant(.listening("")):
                EmptyView()
            case .working: below { line("Transcribing…") }
            case .offer where model.waiting: below { AgentsList(model: model) }
            case .offer:
                below { line(model.opensChat ? "Message Morse" : model.key.isEmpty ? "Talk to Morse" : model.key) }
            case .locked(let app, explains: true):
                below {
                    Text(Pill.lockMessage(app: app, key: model.key)).font(Look.callout).lineLimit(2)
                        .multilineTextAlignment(.center).padding(.horizontal, Look.Space.x24).frame(height: 38)
                }
            case .hint(let key): below { line(Pill.hintMessage(key: key, tapKey: model.key)) }
            case .download(let download): below { DownloadFace(download: download).frame(height: 20) }
            case .cleaning(let provider): below { line(Pill.cleaningMessage(provider: provider)) }
            case .problem(let problem):
                below {
                    ProblemFace(problem: problem, model: model)
                        .padding(.horizontal, Look.Space.x8).frame(height: 40)
                }
            case .copied(let text, let revision): below { copied(text, revision: revision) }
            case .meeting(let meet) where !meet.opened: EmptyView()
            case .meeting(let meet):
                below { MeetRow(meet: meet, model: model).padding(.horizontal, Look.Space.x16).frame(height: 40) }
            case .assistant(let assist): below { assistant(assist) }
            case .chat(let pill):
                NotchChat(model: model, pill: pill, turns: model.chat)
                    // Zero, not nothing, lets it be shorter than its words while the edge comes down.
                    .frame(minHeight: 0, maxHeight: .infinity, alignment: .bottom)
                    // Turns come out of the black under the camera, and older ones sink back into it.
                    .mask {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: camera.height)
                            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                                .frame(height: NotchForm.gap + Look.Space.x12)
                            Color.black
                        }
                    }
                    .transition(arrival(after: 0.16))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func below(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(width: width)
            .padding(.top, camera.height + NotchForm.gap)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(arrival(after: 0.14))
    }

    private func line(_ text: String, keeping end: Text.TruncationMode = .middle) -> some View {
        Text(text).font(Look.callout).lineLimit(1).truncationMode(end).contentTransition(.opacity)
            .padding(.horizontal, Look.Space.x24).frame(height: 20)
    }

    @ViewBuilder private func assistant(_ assist: Pill.Assist) -> some View {
        switch assist {
        // What's heard grows at its end: keep the newest words.
        case .listening(let heard): line(heard, keeping: .head)
        case .working(let step): line(step, keeping: .tail)
        case .ended(_, let text): line(text, keeping: .tail)
        case .saying(let step, let words):
            VStack(spacing: 0) {
                line(step, keeping: .tail)
                Text(words).font(Look.callout).opacity(0.72).lineLimit(1).padding(.horizontal, Look.Space.x24)
            }
        case .confirming:
            AssistFace(assist: assist, model: model).padding(.horizontal, Look.Space.x8).frame(height: 40)
        }
    }

    private func copied(_ text: String, revision: Bool) -> some View {
        HStack(spacing: Look.Space.x12) {
            VStack(alignment: .leading, spacing: Look.Space.x2) {
                Text(verbatim: text).font(Look.bodyStrong).lineLimit(1).privacySensitive()
                Text(revision ? "Revision copied. Select the original first." : "Copied to your clipboard")
                    .font(Look.callout).opacity(0.62)
            }
            Spacer(minLength: 0)
            Text("⌘V").font(Look.label).litInk(.press, else: .black)
                .padding(.horizontal, Look.Space.x12).frame(height: 26)
                .litGlass(13, .press) { Capsule().fill(.white) }
        }
        .padding(.horizontal, Look.Space.x24).padding(.top, Look.Space.x6)
        .frame(height: 46)
    }

    /// Words wait for the face to slide clear of them, and leave at once.
    private func arrival(after delay: Double) -> AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.16).delay(reduceMotion ? 0 : delay)),
            removal: .opacity.animation(.easeOut(duration: 0.05)))
    }
}

/// The conversation and its field, hanging from the camera. It's as tall as what was said,
/// so a new chat is just the field.
private struct NotchChat: View {
    let model: PillPanel.Model
    let pill: Pill
    /// The panel clears its chat on close. Keep the outgoing view's turns for its fade.
    let turns: [Chat.Turn]

    var body: some View {
        VStack(spacing: 0) {
            if !turns.isEmpty {
                ChatBubbles(
                    model: model, turns: turns, composing: model.composing, answering: model.answering, fits: true
                )
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { model.transcriptHeight = $0 }
            }
            switch pill {
            case .chat(let compose): ComposeFace(compose: compose, model: model)
            case .problem(let problem):
                ProblemFace(problem: problem, model: model).padding(
                    [.horizontal, .bottom], Look.Space.x12)
            case .download(let download): DownloadFace(download: download).padding(.bottom, Look.Space.x12)
            default: EmptyView()
            }
        }
        .frame(width: ChatCardGlass.width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            if model.atTop, model.showsChat { model.cardHeight = height }
        }
    }
}

/// Coding-agent sessions waiting for you, in the hover's own type: what happened in which tool on
/// the left, the project folder on the right, an orange mark on each that needs you. The first
/// line is what a click opens.
struct AgentsList: View {
    let model: PillPanel.Model
    /// The inks to draw on: white on the notch's black, the capsule's on the bottom pill.
    var ink: Color = .white

    var body: some View {
        VStack(spacing: 0) {
            ForEach(model.agents) { row in
                HStack(spacing: Look.Space.x8) {
                    Circle().fill(row.needsYou ? Look.waitingDot : ink.opacity(0.5)).frame(width: 5, height: 5)
                    Text(row.title).lineLimit(1)
                    Spacer(minLength: Look.Space.x12)
                    if let folder = row.folder {
                        Text(verbatim: folder).lineLimit(1).truncationMode(.middle).opacity(0.6)
                    }
                }
                .frame(height: NotchForm.agentLine)
            }
            if model.moreAgents > 0 {
                Text("\(model.moreAgents) more").opacity(0.6).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 5 + Look.Space.x8).frame(height: NotchForm.agentLine)
            }
        }
        .font(Look.callout)
        .foregroundStyle(ink)
        .padding(.horizontal, Look.Space.x24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.agentsSpoken)
    }
}

extension AgentsList {
    /// The bottom pill's hover while a coding agent waits: the list on the capsule's ink, and a
    /// click goes to its first line.
    struct Button: View {
        let model: PillPanel.Model

        var body: some View {
            SwiftUI.Button(action: model.click) {
                // The list brings the notch's 24 pt sides: take half back, so the row keeps 12 pt gaps.
                HStack(spacing: -Look.Space.x12) {
                    MorseDot(waiting: true)
                    AgentsList(model: model, ink: Look.capsuleInk).frame(width: NotchForm.agentsWidth)
                    DesktopCompanion(state: .awake, reduced: model.reduceOverride, greets: true)
                }
                .padding(.horizontal, Look.Space.x16)
                .padding(.vertical, Look.Space.x8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
