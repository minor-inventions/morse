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
    @Environment(\.solidControls) private var solid
    @State private var light = PillLight()

    private var face: NotchFace {
        model.atTop ? NotchFace(model.stage, camera: housing.camera) : .resting
    }
    private var out: Bool { model.atTop && housing.out }
    private var camera: CGSize { housing.rect.size }
    private var strip: CGFloat { camera.width + 2 * NotchForm.side }
    /// The hover list's lines while a coding agent waits.
    private var agentLines: Int { model.agents.count + (model.moreAgents > 0 ? 1 : 0) }

    var body: some View {
        let face = face
        // `out`, not the housing's own: on his way to the bottom of another screen the strip leaves with him.
        let form = NotchForm(
            face, housing.presented(fullScreen: false, out: out), agents: agentLines)
        let mark = NotchMark.Shape(face)
        let motion = motion(face), scene = Lit.Scene(mood: PillMood(face), light: light)
        let edge = UnevenRoundedRectangle(
            bottomLeadingRadius: form.corner, bottomTrailingRadius: form.corner, style: .continuous)
        ZStack(alignment: .top) {
            Heard(model: model) { NotchGlass(form: form, scene: scene, sound: $0, motion: motion) }
            NotchWords(face: face, model: model, camera: camera, width: form.width)
                .frame(width: form.width, height: form.height)
                .frame(height: form.height, alignment: .top)
                .clipShape(edge)
                .animation(motion, value: form)
            // Inside the black, like the words: as it shrinks away nothing of him is left on the desktop.
            ZStack(alignment: .top) {
                if case .meeting(let meet) = face, meet.opened, case .recording = meet.state {
                    RecordingStatus(meet: meet, model: model)
                        .offset(
                            x: -(camera.width + NotchForm.recordingSide) / 2, y: (camera.height - Look.Space.x24) / 2)
                    HStack(spacing: Look.Space.x6) {
                        MeetRow(meet: meet, model: model, inNotch: true)
                        MeetingCompanion(meet: meet, model: model, height: 14, dressed: true)
                    }
                    .offset(x: (camera.width + NotchForm.recordingSide) / 2, y: (camera.height - 28) / 2)
                } else {
                    NotchMark(shape: mark, idle: face == .resting || face == .offer, model: model)
                        // Its own fades end here, so the dot slides with the strip and the face.
                        .geometryGroup()
                        .offset(x: beside(face) ? -camera.width / 2 - (form.width < strip ? 14 : 24) : -40, y: middle)
                        .opacity(beside(face) ? 1 : 0)
                        .animation(motion, value: beside(face))
                    NotchCompanion(
                        face: face, camera: camera, middle: middle, out: out, model: model
                    )
                    .animation(motion, value: form)
                }
                if model.recordsBehind, out || face != .resting {
                    // Outside his face, or Finish, in the row beside the camera.
                    RecordingDot().frame(height: 20).offset(x: camera.width / 2 + 46, y: middle).transition(.opacity)
                }
            }
            .frame(width: form.width, height: form.height, alignment: .top)
            .clipShape(edge)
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
        .environment(\.lit, solid ? nil : scene)
        .contentShape(Rectangle())
        .onTapGesture { if clicks(face) { model.click() } }
        .accessibilityElement(children: controls(face) ? .contain : .ignore)
        .accessibilityLabel(spoken(face) + (model.recordsBehind ? ". Recording the meeting" : ""))
        .accessibilityAddTraits(clicks(face) ? .isButton : [])
        .accessibilityAction { if clicks(face) { model.click() } }
        .modifier(MeetActions(meet: model.atTop ? model.stage.meet : nil, model: model))
        .accessibilityHidden(face == .resting && !out)
    }

    private func motion(_ face: NotchFace) -> Animation? {
        guard !reduceMotion else { return nil }
        return switch face {
        case .resting: .spring(duration: 0.34, bounce: 0.06)
        default: .spring(duration: 0.46, bounce: 0.24)
        }
    }

    /// Top of a 20-point row centered on the camera, a point high to match the menu bar's text.
    private var middle: CGFloat { camera.height / 2 - 9 }

    /// Whether Morse's mark sits beside the camera: whenever he's there himself.
    private func beside(_ face: NotchFace) -> Bool {
        switch face {
        case .resting: out
        default: true
        }
    }

    /// A click anywhere on it does the one thing it offers.
    private func clicks(_ face: NotchFace) -> Bool {
        switch face {
        case .resting: out
        case .offer, .locked, .hint, .handsFree: true
        // At rest a click does what it does without a meeting.
        case .meeting(let meet): !meet.opened
        default: false
        }
    }

    private func controls(_ face: NotchFace) -> Bool {
        switch face {
        case .problem: true
        case .meeting(let meet): meet.opened
        default: false
        }
    }

    private func spoken(_ face: NotchFace) -> String {
        switch face {
        case .resting, .offer:
            model.waiting
                ? "\(model.agentsSpoken) Click to go to the first."
                : "Talk to Morse"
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
        case .meeting(let meet): meet.words
        }
    }
}

/// One face throughout, always on his side of the camera.
private struct NotchCompanion: View {
    let face: NotchFace
    let camera: CGSize
    let middle: CGFloat
    let out: Bool
    /// Read only here, and only whether Morse is asleep: the idle eyes take the pointer from it
    /// past SwiftUI (`IdleEyes`).
    let model: PillPanel.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// As tall as the voice bars at full volume.
    private static let height: CGFloat = 16

    private typealias Tuning = IdleMorse.Tuning

    var body: some View {
        let height = Self.height
        // Tucked away, he waits behind the camera and slides out to his side of it.
        let at = CGPoint(x: camera.width / 2 + (hidden && face == .resting ? -20 : 24), y: middle + (20 - height) / 2)
        // Only the idle face reacts to the pointer and to sleep; every other face draws as before.
        let resting = face == .resting && out
        let sleep = resting ? model.idleSleep : IdleSleep()
        // The eyes move on their own layers there; the face draws none of its own.
        let ownEyes = resting && !sleep.reduceMotion
        var pose = CompanionPose()
        pose.smiling = happy
        if ownEyes { pose.openness = 0 } else if resting { pose.lid = sleep.lid }
        let drop = sleep.asleep && !sleep.reduceMotion ? Tuning.drop : 0
        return Hello(greets: face == .offer, reduced: model.reduceOverride ?? reduceMotion) { [pose] beat in
            MorseFace(height: height, expression: expression, pose: pose.widened(beat.eyes))
        }
        .modifier(LitMorse(height: height))
        .dressed(true)
        .offset(y: drop)
        .opacity(sleep.asleep ? 1 - Tuning.dim : 1)
        // Leaving rest (the key pressed) drops whatever it was doing on the first frame;
        // the move to the next face is the same as ever.
        .animation(nil, value: resting)
        .animation(.easeInOut(duration: sleep.asleep ? Tuning.closing : Tuning.opening), value: sleep.asleep)
        // Over the dimming, so the eyes stay as black as the holes they stand for.
        .overlay {
            IdleEyes(feed: model.idleEyes, head: ownEyes ? IdleMorse.Head.drawn(height: height) : nil)
                .frame(width: 64, height: 48)
                .allowsHitTesting(false)
        }
        .animation(nil, value: resting)
        // Or his place takes that `nil` too, and he jumps behind the camera instead of sliding.
        .geometryGroup()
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
        case .pasted: true
        case .meeting(let meet): if case .ready = meet.state { true } else { false }
        default: false
        }
    }

    private var expression: CompanionExpression {
        switch face {
        case .listening, .handsFree: .listening
        case .working, .cleaning: .thinking
        case .meeting(let meet): meet.state.expression
        case .pasted: .landed
        case .copied: .speaking
        default: .rest
        }
    }
}

/// Morse's dot: he's the dash beside it. Live levels while listening and a pulse while working.
private struct NotchMark: View {
    enum Shape: Equatable {
        case dot, bars, dots
        case recording(Pill.Meet.Voice)
        case badge(PillBadge.Kind)

        init(_ face: NotchFace) {
            switch face {
            case .listening, .handsFree: self = .bars
            case .working, .cleaning: self = .dots
            case .locked: self = .badge(.lock)
            case .problem: self = .badge(.problem)
            case .meeting(let meet):
                switch meet.state {
                case .offer: self = .badge(.question)
                case .starting, .writing: self = .dots
                case .recording(_, let voice): self = .recording(voice)
                case .ready: self = .badge(.done)
                case .failed: self = .badge(.problem)
                }
            case .resting, .offer, .hint, .download, .pasted, .copied: self = .dot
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
    private var recording: Pill.Meet.Voice? {
        if case .recording(let voice) = shape { voice } else { nil }
    }

    var body: some View {
        ZStack {
            dots.litInk(shape == .dot ? .still : .alive, else: Look.capsuleInk)
                .opacity(badge == nil && !waiting && recording == nil ? 1 : 0)
            Circle().fill(Look.waitingDot).frame(width: Look.dotSize, height: Look.dotSize).opacity(waiting ? 1 : 0)
            RecordingDot().opacity(recording == nil ? 0 : 1)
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
                WorkingDots()
            } else {
                NotchBars(
                    levels: levels.indices.map { index in
                        // The newest sound is in the middle and moves out to both ends.
                        let away = abs(index - levels.count / 2)
                        return levels[levels.count - 1 - away] * [1, 0.86, 0.62, 0.38][min(3, away)]
                    }, open: shape == .bars, ink: lit == nil ? Look.capsuleInk : .white,
                    splits: lit != nil && !reduceMotion && LensProfile.tunes, still: reduceMotion)
            }
        }
    }
}
