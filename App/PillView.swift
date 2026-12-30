import MorseCore
import MorseDictation
import MorseShell
import SwiftUI

/// Draws the pill, bottom-centered in its panel: one capsule whose size and fill change,
/// with the face for the state inside it. A new face fades in over the old one while the
/// capsule grows or shrinks to fit it, and the capsule's edge clips both, so the pill
/// reads as one shape that changes rather than one view swapped for another
/// (docs/design/pill-motion.md).
struct PillView: View {
    let model: PillPanel.Model
    @Environment(\.solidAssistantControls) private var solid
    @State private var light = PillLight()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Keep the previous dimensions until the incoming face has been measured.
    @State private var lastSize = CGSize.zero
    private var size: CGSize { model.stage.capsuleSize(measured: model.faceSizes, last: lastSize) }
    @State private var chat = ChatLayout(
        size: CGSize(width: ChatCardGlass.width, height: CardInset.chatHeight), hasComposer: false)
    var body: some View {
        let card = model.composing
        let runInChat: Bool = if case .assistant = model.stage.pill { model.showsChat } else { false }
        let reveal = ChatMotion(motion: model.motion)
        let scene = Lit.Scene(mood: PillMood(NotchFace(model.stage, chat: model.showsChat)), light: light)
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            ZStack(alignment: .bottom) {
                if model.showsChat {
                    VStack(spacing: 0) {
                        ChatBubbles(model: model, turns: model.chat, composing: card, answering: model.answering)
                            .padding(.bottom, runInChat ? 0 : Look.Space.x4)
                        if !runInChat {
                            capsule(inset: !card).padding(.bottom, card ? 0 : Look.Space.x12)
                        }
                    }
                    .background {
                        // The panel closes on an outside click. Keep the gaps around
                        // the field and microphone inside the card's hit area.
                        Color.clear
                            .contentShape(RoundedRectangle(cornerRadius: PillShape.cardRadius, style: .continuous))
                            .onTapGesture {}
                            .padding(.bottom, solid ? 0 : -PillBackdrop.apron)
                            .accessibilityHidden(true)
                    }
                    .onGeometryChange(for: ChatLayout.self) { proxy in
                        ChatLayout(size: proxy.size, hasComposer: card)
                    } action: { layout in
                        if model.showsChat { chat = layout }
                    }
                    .zIndex(1)
                    .transition(reveal.contents(pill: false))
                } else {
                    capsule(inset: false)
                        .transition(reveal.contents(pill: true))
                }
            }
            .background(alignment: .bottom) {
                let base = size == .zero ? Look.Voice.resting : size, stage = model.chatOrigin ?? model.stage
                Heard(model: model) { sound in  // only the glass hears each new level, not the whole pill
                    PillSizing(size: base) {
                        PillBackdrop(
                            stage: stage, quiet: !model.waiting, pill: $0, chat: chat, reduced: reveal.reduced,
                            scene: scene, sound: sound, progress: model.showsChat ? 1 : 0)
                    }
                }
                .animation(model.showsChat ? reveal.open : reveal.close, value: model.showsChat)
                .animation(model.motion.shape?.animation, value: stage)
                .frame(width: base.width, height: base.height, alignment: .bottom)
            }
            .modifier(RecordingBehind(model: model))
            .padding(.bottom, Pill.shadowRoom)
        }
        .font(Look.body)
        .environment(\.lit, solid ? nil : scene)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // With the card open the whole panel takes clicks: one outside the card and the
            // conversation closes it, as a click in another app does.
            if card { Color.clear.contentShape(Rectangle()).onTapGesture(perform: model.close) }
        }
    }

    @ViewBuilder private func capsule(inset: Bool) -> some View {
        let stage = model.stage
        let face = PillFace(face: stage.face, pill: stage.pill, bright: stage.landed, model: model)
            .onGeometryChange(for: CGSize.self, of: \.size) { [face = stage.face] new in
                fit(new, face: face)
            }
            .id(stage.face.transitionID)
            .transition(.pillFace(model.motion))
        if stage.face == .compose {
            // Reserve the field's own height immediately, even when the previous capsule was tiny.
            face
        } else {
            let room = inset ? ChatCardGlass.width - 2 * Look.Space.x12 : PillPanel.faceWidth
            Color.clear
                .frame(width: size.width, height: size.height)
                .overlay(alignment: .bottom) {
                    // Measure the incoming face in the available width. Its bottom edge stays fixed.
                    ZStack(alignment: .bottom) { face }
                        .frame(width: room, height: PillPanel.room, alignment: .bottom)
                }
                .clipShape(PillShape())
                .background {
                    if inset { if solid { PillSurface(stage: stage) } else { PillShape().fill(Lit.field) } }
                }
                // Only the capsule changes shape. Animating the card here too would
                // cross-fade two transcripts when a Drive question unlocks scrolling.
                .animation(model.motion.shape?.animation, value: stage)
                // A face that comes back before it has faded reports no size: it's the same view.
                .onChange(of: stage.face) {
                    if let known = model.faceSizes[stage.face] { fit(known, face: stage.face) }
                }
        }
    }

    /// The face for the current state has its size: the capsule moves to fit it.
    /// A face on its way out may still report; it's ignored.
    private func fit(_ new: CGSize, face: Pill.Face) {
        let current = face == model.stage.face
        let still = lastSize == .zero || (model.reduceOverride ?? reduceMotion)
        withAnimation(still ? nil : model.motion.shape?.animation) {
            if model.faceSizes[face] != new { model.faceSizes[face] = new }
            if current, face != .compose { lastSize = new }
        }
        // This synchronously rechecks the pointer and can change the face again.
        if current { model.drawn = new }
    }
}

/// What's inside the capsule for each face. Faces that cover more than one state
/// (the voice bars, the dots) keep their views between those states; only the
/// extras come and go. The face and state are passed in, not read from the model, so
/// a face on its way out keeps drawing itself, not the one replacing it.
private struct PillFace: View {
    let face: Pill.Face
    let pill: Pill
    /// The mark on the dark capsule, after a paste.
    let bright: Bool
    let model: PillPanel.Model

    var body: some View {
        switch face {
        case .mark: DesktopCompanion.mark(model, bright: bright)
        case .voice:
            DictationControls(model: model, listening: true)
                .padding(Look.Space.x6)
                .frame(width: Look.Voice.listening.width, height: Look.Voice.listening.height)
        case .key where model.waiting: AgentsList.Button(model: model)
        case .key:
            Button(action: model.click) {
                MorseRow(opens: true, model: model) {
                    Text(model.opensChat ? "Message Morse" : model.key)
                        .font(Look.bodyMedium).fixedSize().frame(minWidth: 72)
                }
                .foregroundStyle(Look.capsuleInk)
                .padding(.horizontal, PillInset.text)
                .frame(minHeight: 37)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.opensChat ? "Message Morse" : "Talk to Morse")
        case .lock:
            Image(systemName: "lock.fill")
                .font(Look.caption)
                .imageScale(.small)
                .foregroundStyle(.black.opacity(0.7))
                .frame(width: 30, height: 20)
                .accessibilityLabel("Morse can't hear its key in this app")
        case .lockNote:
            let app: String? = if case .locked(let app) = pill { app } else { nil }
            Button(action: model.click) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill").font(Look.callout).imageScale(.small)
                    Text(Pill.lockMessage(app: app, key: model.key)).font(Look.callout).lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Pill.lockMessage(app: app, key: model.key))
            .accessibilityHint("Click to talk to Morse")
        case .dots where pill == .working:
            DictationControls(model: model, listening: false)
                .padding(Look.Space.x6)
                .frame(width: Look.Voice.listening.width, height: Look.Voice.listening.height)
        case .dots:
            HStack(spacing: 8) {
                WorkingDots()
                if case .cleaning(let provider) = pill {
                    Text(Pill.cleaningMessage(provider: provider))
                        .font(Look.callout)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.pillFace(model.motion))
                }
                PillCompanion(expression: .thinking, reduceOverride: model.reduceOverride)
            }
            .padding(.horizontal, PillInset.text).frame(height: 30).foregroundStyle(Look.capsuleInk)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pill == .working ? "Morse is working" : cleaningLabel(pill))
        case .copied:
            if case .copied(let text, let revision) = pill {
                if !revision {
                    MorseRow(model: model) {
                        Text("Copied instead")
                        PasteKey()
                    }
                    .font(Look.bodyMedium).foregroundStyle(Look.capsuleInk)
                    .padding(.horizontal, Look.Space.x16).frame(height: 42)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Copied instead. Press Command V to paste.")
                } else {
                    CopiedLayout {
                        VStack(spacing: Look.Space.x6) {
                            Text(verbatim: text)
                                .font(Look.bodyMedium)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .privacySensitive()
                            HStack(spacing: Look.Space.x6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .litInk(else: Lit.Tone.done.ink)
                                    .accessibilityHidden(true)
                                Text("Revision copied")
                                Text("·").accessibilityHidden(true)
                                Text("Select original, then ⌘V")
                            }
                            .font(Look.callout)
                            .foregroundStyle(Look.capsuleInk.opacity(0.76))
                        }
                    }
                    .foregroundStyle(Look.capsuleInk)
                    .padding(.horizontal, Look.Space.x24)
                    .padding(.vertical, Look.Space.x12)
                    .accessibilityElement(children: .combine)
                }
            }
        case .problem:
            if case .problem(let problem) = pill { RecoveryFace(problem: problem, model: model) }
        case .hint:
            let key: String = if case .hint(let key) = pill { key } else { model.key }
            let message = Pill.hintMessage(key: key, tapKey: model.key)
            Button(action: model.click) {
                Text(message)
                    .font(Look.callout)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, PillInset.text)
                    .frame(height: 30)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(message)
            .accessibilityHint("Click to talk to Morse")
        case .download:
            if case .download(let download) = pill { DownloadFace(download: download) }
        case .strip, .caption, .countdown:
            if case .assistant(let assist) = pill {
                if model.replyTo != nil && face != .countdown {
                    Button(action: model.click) { AssistFace(assist: assist, model: model) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the chat to reply")
                } else {
                    AssistFace(assist: assist, model: model)
                }
            }
        case .compose: if case .chat(let compose) = pill { ComposeFace(compose: compose, model: model) }
        case .meeting: if case .meeting(let shown) = pill { MeetFace(meet: model.stage.meet ?? shown, model: model) }
        }
    }

    private func cleaningLabel(_ pill: Pill) -> String {
        if case .cleaning(let provider) = pill { return Pill.cleaningMessage(provider: provider) }
        return "Morse is working"
    }
}

struct ProblemFace: View {
    let problem: Problem
    let model: PillPanel.Model
    var body: some View {
        HStack(spacing: 8) {
            // Two lines rather than cut off mid-sentence.
            Text(problem.message)
                .font(Look.callout)
                .foregroundStyle(.white)
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
            if let fix = problem.fix {
                Button(action: model.fix) {
                    Text(fix.label)
                        .font(Look.label)
                        .litInk(.press, .trouble, else: .black)
                        .padding(.horizontal, PillInset.buttonText)
                        .frame(height: 22)
                        .litGlass(11, .press, .trouble) { Capsule().fill(.white.opacity(0.9)) }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Button(action: model.dismiss) {
                Image(systemName: "xmark")
                    .font(Look.caption)
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(width: 20, height: 20)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .frame(minHeight: 34)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(problem.message)
    }
}

struct DownloadFace: View {
    let download: Pill.Download
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            Text(download.message)
                .font(Look.callout, tabular: true)
                .foregroundStyle(.white.opacity(0.85))
            if case .downloading(let fraction) = download {
                let done = min(1, max(0, fraction))
                Capsule()
                    .fill(.white.opacity(0.2))
                    .frame(width: 48, height: 3)
                    .overlay(alignment: .leading) {
                        Capsule().fill(.white).frame(width: 48 * done, height: 3)
                    }
                    // Progress is constant motion: linear, a little behind the ticks.
                    .animation(reduceMotion ? nil : .linear(duration: 0.25), value: done)
            }
        }
        .padding(.horizontal, PillInset.text)
        .frame(height: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(download.message)
    }
}

@MainActor extension Pill.Timing {
    var animation: Animation {
        .timingCurve(curve.x1, curve.y1, curve.x2, curve.y2, duration: duration * PillPanel.slowdown)
    }
}

@MainActor extension AnyTransition {
    /// A face arriving fades in from a touch smaller and blurred, with the capsule's
    /// timing; one leaving fades out the same way, quicker. Reduce Motion: a fade only.
    static func pillFace(_ motion: Pill.Motion) -> AnyTransition {
        let hidden = FaceFade(opacity: 0, scale: motion.scale, blur: motion.blur)
        let shown = FaceFade(opacity: 1, scale: 1, blur: 0)
        return .asymmetric(
            insertion: .modifier(active: hidden, identity: shown).animation(motion.content.animation),
            removal: .modifier(active: hidden, identity: shown).animation(motion.leave.animation))
    }
}

private struct FaceFade: ViewModifier {
    let opacity: Double
    let scale: Double
    let blur: Double

    func body(content: Content) -> some View {
        content.opacity(opacity).scaleEffect(scale).blur(radius: blur)
    }
}

/// The pill's own insets, tuned with its shape (docs/design/pill-motion.md); everything else
/// comes from `Look`.
private enum PillInset {
    /// Words inside the capsule.
    static let text: CGFloat = 14
    /// Words inside the problem face's button.
    static let buttonText: CGFloat = 10
}

/// Fit short phrases snugly, then measure again at the capped width so wrapped
/// text adds a line of height without consuming the capsule's padding.
private struct CopiedLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(352, proposal.width ?? 352, subviews[0].sizeThatFits(.unspecified).width)
        return subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
