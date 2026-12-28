import MorseCompanion
import MorseShell
import SwiftUI

/// The notch grown around what Morse is doing. The row beside the camera is always Morse
/// itself: its dot, bars or dots on the left and its face on the right. Anything to read or
/// click comes down below it, out of the same black.
struct NotchView: View {
    let model: PillPanel.Model
    let housing: PillHousing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.solidAssistantControls) private var solid
    @State private var light = PillLight()

    private var face: NotchFace {
        model.atTop ? NotchFace(model.stage, chat: model.showsChat, camera: housing.camera) : .resting
    }
    private var out: Bool { model.atTop && housing.out }
    private var camera: CGSize { housing.rect.size }
    private var strip: CGFloat { camera.width + 2 * NotchForm.side }
    /// The hover list's lines while a coding agent waits.
    private var agentLines: Int { model.agents.count + (model.moreAgents > 0 ? 1 : 0) }

    var body: some View {
        let face = face
        let form = NotchForm(face, housing, card: model.cardHeight, agents: agentLines)
        let mark = NotchMark.Shape(face, progress: model.progress)
        let motion = motion(face), scene = Lit.Scene(mood: PillMood(face), light: light)
        ZStack(alignment: .top) {
            Heard(model: model) { NotchGlass(form: form, scene: scene, sound: $0, motion: motion) }
            NotchWords(face: face, model: model, camera: camera, width: form.width)
                .frame(width: form.width, height: form.height - form.apron)
                .frame(height: form.height, alignment: .top)
                .clipShape(
                    UnevenRoundedRectangle(
                        bottomLeadingRadius: form.corner, bottomTrailingRadius: form.corner, style: .continuous)
                )
                .animation(motion, value: form)
            NotchMark(shape: mark, idle: face == .resting || face == .offer, model: model)
                .offset(x: beside(face) ? -camera.width / 2 - (form.width < strip ? 14 : 24) : -40, y: middle)
                .opacity(beside(face) ? 1 : 0)
                .animation(motion, value: beside(face))
            NotchCompanion(
                face: face, progress: model.progress, camera: camera, middle: middle, out: out,
                floats: housing.floats, model: model
            )
            .animation(motion, value: form)
            if face == .handsFree(finish: true) {
                Image(systemName: "stop.fill").font(Look.caption).litInk(.ready, else: .black)
                    .frame(width: 20, height: 20).litGlass(10, .ready) { Circle().fill(.white) }
                    .offset(x: camera.width / 2 + 24, y: middle)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(motion, value: face == .handsFree(finish: true))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .readsLightMode()
        .environment(\.lit, solid || (face == .resting && !housing.camera) ? nil : scene)
        .contentShape(Rectangle())
        .onTapGesture { if clicks(face) { model.click() } }
        .accessibilityElement(children: controls(face) ? .contain : .ignore)
        .accessibilityLabel(spoken(face))
        .accessibilityAddTraits(clicks(face) ? .isButton : [])
        .accessibilityAction { if clicks(face) { model.click() } }
        .accessibilityHidden(face == .resting && !out)
    }

    private func motion(_ face: NotchFace) -> Animation? {
        guard !reduceMotion else { return nil }
        return switch face {
        case .resting: .spring(duration: 0.34, bounce: 0.06)
        // The tallest shape: the same bounce would throw it.
        case .chat: .spring(duration: 0.48, bounce: 0.12)
        default: .spring(duration: 0.46, bounce: 0.24)
        }
    }

    /// Top of a 20-point row centered on the camera, a point high to match the menu bar's text.
    private var middle: CGFloat { camera.height / 2 - 9 }

    /// Whether Morse's mark sits beside the camera. A card about one thing has its own.
    private func beside(_ face: NotchFace) -> Bool {
        switch face {
        case .resting: out && housing.camera
        case .copied: false
        default: true
        }
    }

    /// A click anywhere on it does the one thing it offers.
    private func clicks(_ face: NotchFace) -> Bool {
        switch face {
        case .resting: out
        case .offer, .locked, .hint, .handsFree, .assistant(.ended): true
        case .assistant(.working), .assistant(.saying): model.replyTo != nil
        default: false
        }
    }

    private func controls(_ face: NotchFace) -> Bool {
        switch face {
        case .problem, .chat, .assistant(.confirming): true
        default: false
        }
    }

    private func spoken(_ face: NotchFace) -> String {
        switch face {
        case .resting, .offer:
            model.waiting
                ? "\(model.agentsSpoken) Click to go to the first."
                : model.opensChat ? "Message Morse" : "Talk to Morse"
        case .locked(let app, _): Pill.lockMessage(app: app, key: model.key)
        case .hint(let key): Pill.hintMessage(key: key, tapKey: model.key)
        case .download(let download): download.message
        case .problem(let problem): problem.message
        case .listening: "Listening"
        case .handsFree: "Finish dictation"
        case .working: "Morse is working"
        case .cleaning(let provider): Pill.cleaningMessage(provider: provider)
        case .pasted: "Pasted"
        case .copied(let text, let revision): "\(text). \(revision ? "Revision copied" : "Copied to the clipboard")"
        case .assistant(.listening(let heard)): "Morse is listening: \(heard)"
        case .assistant(.working(let step)): "Morse is working: \(step)"
        case .assistant(.saying(let step, let words)): "\(step). Morse says: \(words)"
        case .assistant(.ended(_, let text)): text
        case .assistant(.confirming), .chat: "Morse"
        }
    }
}

/// One face throughout: beside the camera while Morse works, down into the copied card when
/// that's what it has to say.
private struct NotchCompanion: View {
    let face: NotchFace
    let progress: Pill?
    let camera: CGSize
    let middle: CGFloat
    let out: Bool
    let floats: Bool
    /// Read only here, and only whether Morse is asleep: the idle eyes take the pointer from it
    /// past SwiftUI (`IdleEyes`).
    let model: PillPanel.Model
    /// As tall as the voice bars at full volume.
    private static let height: CGFloat = 16

    private typealias Tuning = IdleMorse.Tuning

    var body: some View {
        let card: Bool = if case .copied = face { true } else { false }
        let height = card ? 20 : Self.height
        let at =
            card
            ? CGPoint(x: -163, y: camera.height + 21)
            : face == .resting && floats
                ? CGPoint(x: 0, y: camera.height + PillHousing.floatGap)
                // Tucked away, he waits behind the camera and slides out to his side of it.
                : CGPoint(
                    x: camera.width / 2 + (hidden && face == .resting ? -20 : 24), y: middle + (20 - height) / 2)
        // Only the idle face reacts to the pointer and to sleep; every other face draws as before.
        let resting = face == .resting && out
        let floating = resting && floats
        let sleep = resting ? model.idleSleep : IdleSleep()
        // The eyes move on their own layers there; the face draws none of its own.
        let ownEyes = resting && !sleep.reduceMotion
        var pose = CompanionPose()
        pose.smiling = happy
        if ownEyes { pose.openness = 0 } else if resting { pose.lid = sleep.lid }
        let drop = sleep.asleep && !sleep.reduceMotion ? Tuning.drop : 0
        return MorseFace(height: height, expression: expression, pose: pose)
            .foregroundStyle(floating ? Color.black : Color.white)
            .modifier(LitMorse(height: height))
            // Whole points wide, so the face and its rim land on the same pixels.
            .frame(width: floating ? IdleMorse.Head.drawn(height: height).size.width.rounded(.up) : nil)
            .background {
                if floating {
                    // The white backing also fills the eye cutouts with Reduce Motion.
                    Capsule().fill(.white).padding(-0.6)
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                }
            }
            // Beside the camera he has black all round; in the copied card the words are close.
            .dressed(!card)
            .offset(y: drop)
            .opacity(sleep.asleep ? 1 - Tuning.dim : 1)
            // Leaving rest (the key pressed) drops whatever it was doing on the first frame;
            // the move to the next face is the same as ever.
            .animation(nil, value: resting)
            .animation(.easeInOut(duration: sleep.asleep ? Tuning.closing : Tuning.opening), value: sleep.asleep)
            // Keep the eyes at full contrast as the sleeping face dims.
            .overlay {
                IdleEyes(
                    feed: model.idleEyes, head: ownEyes ? IdleMorse.Head.drawn(height: height) : nil,
                    light: floating
                )
                .frame(width: 64, height: 48)
                .allowsHitTesting(false)
            }
            // Floating, he has no dot of his own: the orange one comes with a waiting agent. Beside the
            // camera it's `NotchMark`'s.
            .overlay {
                if floating, sleep.agents.waiting {
                    Circle().fill(Look.waitingDot).frame(width: Look.dotSize, height: Look.dotSize)
                        .offset(x: -height * Tuning.Waiting.dotOffset, y: drop)
                        .opacity(sleep.asleep ? 1 - Tuning.dim : 1)
                        .animation(
                            sleep.reduceMotion
                                ? nil : .easeInOut(duration: sleep.asleep ? Tuning.closing : Tuning.opening),
                            value: sleep.asleep
                        )
                        .transition(
                            .opacity.animation(sleep.reduceMotion ? nil : .easeOut(duration: Tuning.Waiting.fade)))
                }
            }
            .animation(nil, value: resting)
            .offset(x: at.x, y: at.y)
            .opacity(hidden ? 0 : 1)
            .accessibilityHidden(true)
    }

    private var hidden: Bool {
        switch face {
        case .resting: !out
        case .locked, .handsFree(finish: true): true
        default: false
        }
    }

    private var happy: Bool {
        switch face {
        case .pasted, .assistant(.ended(.done, _)): true
        default: false
        }
    }

    private var expression: CompanionExpression {
        switch face {
        case .listening, .handsFree, .assistant(.listening), .chat(.chat(.listening)): .listening
        case .working, .cleaning, .assistant(.working), .chat(.chat(.working)): .thinking
        case .pasted, .assistant(.ended(.done, _)): .landed
        case .copied: .speaking
        case .assistant(.saying): .thinking
        case .chat(let pill):
            switch progress ?? pill {
            case .assistant(.working), .assistant(.saying): .thinking
            default: .rest
            }
        default: .rest
        }
    }
}

/// Morse's dot: he's the dash beside it. Live levels while listening and a pulse while working.
private struct NotchMark: View {
    enum Shape: Equatable {
        case dot, bars, dots
        case badge(PillBadge.Kind)

        init(_ face: NotchFace, progress: Pill?) {
            switch face {
            case .listening, .handsFree: self = .bars
            case .working, .cleaning: self = .dots
            case .locked: self = .badge(.lock)
            case .assistant(let assist): self = Shape(assist)
            case .problem, .chat(.problem): self = .badge(.problem)
            case .chat(.chat(.listening)): self = .bars
            case .chat(.chat(.working)): self = .dots
            case .chat(let pill):
                if case .assistant(let assist) = progress ?? pill { self = Shape(assist) } else { self = .dot }
            case .resting, .offer, .hint, .download, .pasted, .copied: self = .dot
            }
        }

        private init(_ assist: Pill.Assist) {
            switch assist {
            case .listening: self = .bars
            case .working, .saying: self = .dots
            case .confirming: self = .dot
            case .ended(.done, _): self = .badge(.done)
            case .ended(.failed, _): self = .badge(.failed)
            case .ended(.stopped, _): self = .badge(.stopped)
            }
        }
    }

    let shape: Shape
    /// At rest or hovered: orange while a coding agent waits, and asleep it dims with him.
    let idle: Bool
    /// Its levels are read here, so that the bars, not the whole notch, follow a voice.
    let model: PillPanel.Model
    private var levels: [Double] { model.levels }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lit) private var lit

    private var waiting: Bool { idle && model.waiting }
    private var asleep: Bool { idle && model.idleSleep.asleep }

    private var badge: PillBadge.Kind? {
        if case .badge(let badge) = shape { badge } else { nil }
    }

    var body: some View {
        ZStack {
            dots.litInk(shape == .dot ? .still : .alive, else: Look.capsuleInk)
                .opacity(badge == nil && !waiting ? 1 : 0)
            Circle().fill(Look.waitingDot).frame(width: Look.dotSize, height: Look.dotSize).opacity(waiting ? 1 : 0)
            if let badge {
                PillBadge(badge: badge).transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2), value: badge)
        // A take drops the orange on its first frame.
        .animation(waiting && !reduceMotion ? .easeOut(duration: IdleMorse.Tuning.Waiting.fade) : nil, value: waiting)
        .opacity(asleep ? 1 - IdleMorse.Tuning.dim : 1)
        .animation(
            idle ? .easeInOut(duration: asleep ? IdleMorse.Tuning.closing : IdleMorse.Tuning.opening) : nil,
            value: asleep
        )
        .frame(width: 40, height: 20)
        .accessibilityHidden(true)
    }

    private var dots: some View {
        Group {
            if shape == .dots {
                HStack(spacing: Look.Space.x4) {
                    ForEach(0..<3) { index in
                        if !reduceMotion {
                            // Core Animation breathes them, so a task doesn't redraw the notch every frame.
                            DotPulse(ink: lit == nil ? Look.capsuleInk : .white, lag: Double(index))
                                .frame(width: index == 1 ? 12 : 4, height: 4)
                                .mask(Capsule())
                        } else {
                            Capsule().frame(width: index == 1 ? 12 : 4, height: 4)
                        }
                    }
                }
            } else {
                ZStack {
                    ForEach(levels.indices, id: \.self) { index in
                        let place = index - levels.count / 2
                        let width: CGFloat = shape == .bars ? 3 : Look.dotSize
                        // The newest sound is in the middle and moves out to both ends, as in the chat.
                        let level = levels[levels.count - 1 - abs(place)] * [1, 0.86, 0.62, 0.38][min(3, abs(place))]
                        Color.clear.frame(width: shape == .bars ? 7 : width, height: 20)
                            .overlay {
                                MeterBar(
                                    width: width, resting: width, range: shape == .bars ? 14 : 0, level: level
                                )
                                .animation(
                                    shape == .bars && !reduceMotion ? .linear(duration: 0.09) : nil, value: level)
                            }
                            .geometryGroup()
                            .offset(x: shape == .bars ? CGFloat(place) * 5 : 0)
                            // The dot is only the middle one: seven stacked harden its edge and undo dimming.
                            .opacity(shape == .dot && place != 0 ? 0 : 1)
                            .animation(opening(abs(place)), value: shape)
                    }
                }
            }
        }
    }

    /// The dot is clear of the camera before it opens, and it opens from the middle.
    private func opening(_ distance: Int) -> Animation? {
        guard !reduceMotion else { return nil }
        return shape == .bars
            ? .spring(duration: 0.34, bounce: 0.30).delay(0.10 + Double(distance) * 0.014)
            : .spring(duration: 0.26, bounce: 0.16)
    }
}
