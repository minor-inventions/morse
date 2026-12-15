import MorseCore
import SwiftUI

/// Draws the pill, bottom-centered in its panel: one capsule whose size and fill change,
/// with the face for the state inside it. A new face fades in over the old one while the
/// capsule grows or shrinks to fit it, and the capsule's edge clips both, so the pill
/// reads as one shape that changes rather than one view swapped for another
/// (docs/design/pill-motion.md).
struct PillView: View {
    let model: PillPanel.Model
    /// The capsule's size as drawn; animates to fit each new face.
    @State private var size = CGSize.zero

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            capsule.padding(.bottom, Pill.shadowRoom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var capsule: some View {
        let stage = model.stage
        return Color.clear
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .bottom) {
                // Laid out in the panel's room (500 pt at most, as wide as a problem
                // gets), not the capsule, so a face that's arriving takes its own size
                // rather than the size it's growing from. Sat on the capsule's bottom
                // edge, which never moves, so a face is never placed by a size that's
                // still on its way.
                ZStack(alignment: .bottom) {
                    PillFace(face: stage.face, pill: stage.pill, bright: stage.surface == .solid, model: model)
                        .onGeometryChange(for: CGSize.self, of: \.size) { [face = stage.face] new in
                            fit(new, face: face)
                        }
                        .id(stage.face)
                        .transition(.pillFace(model.motion))
                }
                .frame(
                    width: PillPanel.size.width - 20, height: PillPanel.size.height - Pill.shadowRoom,
                    alignment: .bottom)
            }
            .clipShape(Capsule())
            .background(PillSurface(stage: stage))
    }

    /// The face for the current state has its size: the capsule moves to fit it.
    /// A face on its way out may still report; it's ignored.
    private func fit(_ new: CGSize, face: Pill.Face) {
        guard face == model.stage.face else { return }
        model.drawn = new
        guard size != new else { return }
        // The very first size has nothing to grow from.
        withAnimation(size == .zero ? nil : model.motion.shape?.animation) { size = new }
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
        case .mark:
            // The mark, faint (decision record 11); bright for a moment after a paste.
            Mark.idle.view(height: 8)
                .foregroundStyle(.white.opacity(bright ? 1 : 0.65))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .accessibilityLabel("Morse")
        case .key:
            Button(action: model.click) {
                Text(model.key)
                    .font(Look.callout)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, PillInset.text)
                    .frame(height: 30)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Talk to Morse")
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
        case .voice:
            VoiceFace(model: model, handsFree: pill == .handsFree, waiting: pill == .followUp)
        case .speaking:
            HStack(spacing: Look.Space.x8) {
                Label("Speaking", systemImage: "speaker.wave.2.fill")
                    .font(Look.bodyStrong)
                Text("Esc to stop").font(Look.callout).opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, Look.Space.x16)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: Look.speakingHeight)
            .accessibilityElement(children: .combine)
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
            }
            .padding(.horizontal, PillInset.text)
            .frame(height: 30)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pill == .working ? "Morse is working" : cleaningLabel(pill))
        case .problem:
            if case .problem(let problem) = pill { ProblemFace(problem: problem, model: model) }
        case .hint:
            let key: String = if case .hint(let key) = pill { key } else { model.key }
            Button(action: model.click) {
                Text(Pill.hintMessage(key: key))
                    .font(Look.callout)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, PillInset.text)
                    .frame(height: 30)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Pill.hintMessage(key: key))
            .accessibilityHint("Click to talk to Morse")
        case .download:
            if case .download(let download) = pill { DownloadFace(download: download) }
        }
    }

    private func cleaningLabel(_ pill: Pill) -> String {
        if case .cleaning(let provider) = pill { return Pill.cleaningMessage(provider: provider) }
        return "Morse is working"
    }
}

/// The voice bars; hands-free adds its clock and finish button, which fade in as
/// the capsule widens for them.
private struct VoiceFace: View {
    let model: PillPanel.Model
    let handsFree: Bool
    /// The follow-up window (ADR 0040): the bars dimmed, listening for more.
    var waiting = false

    var body: some View {
        HStack(spacing: 8) {
            // A question, not dictation: a shape, so it reads without color (ADR 0037).
            if model.asking {
                Circle()
                    .fill(.white)
                    .frame(width: 6, height: 6)
                    .transition(.pillFace(model.motion))
            }
            LevelBars(levels: model.levels)
                .opacity(waiting ? 0.4 : 1)
                .animation(Pill.Timing(.ease, 0.2).animation, value: waiting)
            if handsFree {
                HStack(spacing: 8) {
                    TimelineView(.periodic(from: model.since, by: 1)) { context in
                        Text(Pill.clock(context.date.timeIntervalSince(model.since)))
                            .font(Look.callout.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    Button(action: model.click) {
                        RoundedRectangle(cornerRadius: Look.Space.x2)
                            .fill(.white)
                            .frame(width: 7, height: 7)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(.white.opacity(0.16)))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Finish")
                }
                .transition(.pillFace(model.motion))
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, handsFree ? PillInset.button : Look.Space.x12)
        .frame(height: 30)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            waiting
                ? "Morse is listening for a follow-up"
                : model.asking
                    ? (handsFree ? "Morse is listening for a question hands-free" : "Morse is listening for a question")
                    : (handsFree ? "Morse is listening hands-free" : "Morse is listening"))
    }
}

private struct ProblemFace: View {
    let problem: Problem
    let model: PillPanel.Model

    var body: some View {
        HStack(spacing: 8) {
            // The ! sits in the mark's full 22 pt box; trim the empty sides.
            Mark.problem.view(height: 12).foregroundStyle(.white)
                .padding(.horizontal, -4)
                .accessibilityHidden(true)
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
                        .font(Look.callout.weight(.medium))
                        .foregroundStyle(.black)
                        .padding(.horizontal, PillInset.buttonText)
                        .frame(height: 22)
                        .background(.white.opacity(0.9), in: Capsule())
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

private struct DownloadFace: View {
    let download: Pill.Download
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            Text(download.message)
                .font(Look.callout.monospacedDigit())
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

/// The mark at work: the dash broken into three dots, fading (decision record 11).
private struct WorkingDots: View {
    var body: some View {
        HStack(spacing: 4) {
            ForEach([1.0, 0.6, 0.3], id: \.self) { opacity in
                Circle().fill(.white.opacity(opacity)).frame(width: 5, height: 5)
            }
        }
    }
}

/// The live voice level: one bar per recent reading, newest on the right, after the
/// mark's dot. The dash has come alive, as in the menu bar (decision record 11).
private struct LevelBars: View {
    let levels: [Double]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: PillInset.bars) {
            Circle().fill(.white).frame(width: 5, height: 5)
            HStack(spacing: 2) {
                ForEach(levels.indices, id: \.self) { index in
                    Capsule()
                        .fill(.white)
                        .frame(width: 3, height: 3 + 13 * levels[index])
                }
            }
            // A new level comes 20 times a second: glide between them, in step, so the
            // bars read as a voice rather than a flicker. Reduce Motion: they jump.
            .animation(reduceMotion ? nil : .linear(duration: 0.05), value: levels)
        }
        .frame(height: 16)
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
    /// Between the clock and the hands-free finish button's edge.
    static let button: CGFloat = 5
    /// Words inside the problem face's button.
    static let buttonText: CGFloat = 10
    /// The listening dot to the first voice bar.
    static let bars: CGFloat = 5
}
