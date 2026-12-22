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

    private var face: NotchFace {
        model.atTop ? NotchFace(model.stage, chat: model.showsChat, camera: housing.camera) : .resting
    }
    private var depth: CGFloat { model.atTop ? housing.idleDepth : 0 }
    private var camera: CGSize { housing.rect.size }
    private var strip: CGFloat { camera.width + 2 * NotchForm.side }

    var body: some View {
        let face = face
        let form = NotchForm(face, housing, card: model.cardHeight)
        let mark = NotchMark.Shape(face, progress: model.progress)
        let motion = motion(face)
        ZStack(alignment: .top) {
            NotchGlass(form: form, opaque: solid).animation(motion, value: form)
            NotchWords(face: face, model: model, camera: camera, width: form.width)
                .frame(width: form.width, height: form.height)
                .clipShape(
                    UnevenRoundedRectangle(
                        bottomLeadingRadius: form.corner, bottomTrailingRadius: form.corner, style: .continuous)
                )
                .animation(motion, value: form)
            NotchMark(shape: mark, levels: model.levels)
                .offset(x: beside(face) ? -camera.width / 2 - (form.width < strip ? 14 : 22.5) : -40, y: middle)
                .opacity(beside(face) ? 1 : 0)
                .animation(motion, value: beside(face))
            NotchCompanion(face: face, progress: model.progress, camera: camera, middle: middle, depth: depth)
                .animation(motion, value: form)
            if face == .handsFree(finish: true) {
                Image(systemName: "stop.fill").font(Look.caption).foregroundStyle(.black)
                    .frame(width: 20, height: 20).background(.white, in: Circle())
                    .offset(x: camera.width / 2 + 24, y: middle)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(motion, value: face == .handsFree(finish: true))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .contentShape(Rectangle())
        .onTapGesture { if clicks(face) { model.click() } }
        .accessibilityElement(children: controls(face) ? .contain : .ignore)
        .accessibilityLabel(spoken(face))
        .accessibilityAddTraits(clicks(face) ? .isButton : [])
        .accessibilityAction { if clicks(face) { model.click() } }
        .accessibilityHidden(face == .resting && depth == 0)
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
        case .resting, .copied: false
        default: true
        }
    }

    /// A click anywhere on it does the one thing it offers.
    private func clicks(_ face: NotchFace) -> Bool {
        switch face {
        case .resting: depth > 0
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
        case .resting, .offer: model.opensChat ? "Message Morse" : "Talk to Morse"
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
    let depth: CGFloat

    var body: some View {
        let card: Bool = if case .copied = face { true } else { false }
        let at =
            card
            ? CGPoint(x: -163, y: camera.height + 21)
            : face == .resting
                ? CGPoint(x: 0, y: camera.height + (depth - 13.5) / 2)
                : CGPoint(x: camera.width / 2 + 24, y: middle + 3)
        var pose = CompanionPose()
        pose.smiling = happy
        return MorseFace(height: 13.5, expression: expression, pose: pose, blinks: face == .resting && depth > 0)
            .scaleEffect(card ? 1.5 : face == .resting && depth == 16 ? 0.86 : 1)
            .offset(x: at.x, y: at.y)
            .opacity(hidden ? 0 : 1)
            .accessibilityHidden(true)
    }

    private var hidden: Bool {
        switch face {
        case .resting: depth == 0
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

/// A quiet signal on hover, live levels while listening and a pulse while working.
private struct NotchMark: View {
    enum Shape: Equatable {
        case dot, bars, dots, signal
        case symbol(String, Color)

        init(_ face: NotchFace, progress: Pill?) {
            switch face {
            case .listening, .handsFree: self = .bars
            case .working, .cleaning: self = .dots
            case .locked: self = .symbol("lock.fill", .white.opacity(0.8))
            case .assistant(let assist): self = Shape(assist)
            case .problem, .chat(.problem): self = .symbol("exclamationmark.circle.fill", .white)
            case .chat(.chat(.listening)): self = .bars
            case .chat(.chat(.working)): self = .dots
            case .chat(let pill):
                if case .assistant(let assist) = progress ?? pill { self = Shape(assist) } else { self = .signal }
            case .offer: self = .signal
            case .resting, .hint, .download, .pasted, .copied: self = .dot
            }
        }

        private init(_ assist: Pill.Assist) {
            switch assist {
            case .listening: self = .bars
            case .working, .saying: self = .dots
            case .confirming: self = .dot
            case .ended(.done, _): self = .symbol("checkmark.circle.fill", Look.success)
            case .ended(.failed, _): self = .symbol("exclamationmark.circle.fill", Look.danger)
            case .ended(.stopped, _): self = .symbol("stop.circle.fill", .white.opacity(0.7))
            }
        }
    }

    let shape: Shape
    let levels: [Double]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var symbol: (name: String, color: Color)? {
        if case .symbol(let name, let color) = shape { (name, color) } else { nil }
    }

    var body: some View {
        ZStack {
            dots.foregroundStyle(Look.visualLine).opacity(symbol == nil ? 1 : 0)
            if let symbol {
                Image(systemName: symbol.name).font(Look.bodyMedium).foregroundStyle(symbol.color)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2), value: symbol?.name)
        .frame(width: 40, height: 20)
        .accessibilityHidden(true)
    }

    private var dots: some View {
        TimelineView(.animation(paused: shape != .dots || reduceMotion)) { tick in
            let time = tick.date.timeIntervalSinceReferenceDate
            if shape == .signal || shape == .dots {
                HStack(spacing: Look.Space.x4) {
                    ForEach(0..<3) { index in
                        Capsule().frame(width: index == 1 ? 12 : 4, height: 4)
                            .opacity(shape == .dots && !reduceMotion ? 0.72 + 0.28 * sin(time * 5 - Double(index)) : 1)
                    }
                }
            } else {
                ZStack {
                    ForEach(levels.indices, id: \.self) { index in
                        let place = index - levels.count / 2
                        let width: CGFloat = shape == .bars ? 3 : 6
                        Color.clear.frame(width: 7, height: 20)
                            .overlay {
                                MeterBar(
                                    width: width, resting: width, range: shape == .bars ? 14 : 0, level: levels[index]
                                )
                                .animation(
                                    shape == .bars && !reduceMotion ? .linear(duration: 0.05) : nil,
                                    value: levels[index])
                            }
                            .geometryGroup()
                            .offset(x: shape == .bars ? CGFloat(place) * 5 : 0)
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
