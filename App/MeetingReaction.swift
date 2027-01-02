import MorseCompanion
import MorseShell
import SwiftUI

/// A shared tap timestamp keeps the two surfaces in phase, including after a switch to the notch.
private struct MeetingMotion<Content: View>: View {
    let feedback: Pill.Meet.Feedback?
    let model: PillPanel.Model
    @ViewBuilder let content: (Pill.Meet.MarkReaction) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playing = false

    private var reduced: Bool { model.reduceOverride ?? reduceMotion }

    var body: some View {
        TimelineView(.animation(paused: !playing || reduced)) { frame in
            content(playing && !reduced ? feedback?.reaction(at: frame.date) ?? .still : .still)
        }
        .task(id: feedback) {
            guard let feedback, case .marked(_, let at, _) = feedback else {
                playing = false
                return
            }
            let now = Date.now
            let remaining = feedback.reaction(at: now, reduced: reduced).duration - now.timeIntervalSince(at)
            guard remaining > 0 else {
                playing = false
                return
            }
            playing = true
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            playing = false
        }
    }
}

struct MeetingCompanion: View {
    let meet: Pill.Meet
    let model: PillPanel.Model
    let height: CGFloat
    var dressed = false

    private func pose(_ motion: Pill.Meet.MarkReaction) -> CompanionPose {
        var pose = CompanionPose()
        guard motion != .still else { return pose }
        pose.gaze = CGSize(
            width: -0.3 - 2.52 * motion.glance,
            height: 0.44 + 0.68 * motion.glance - 1.09 * motion.wide + 1.5 * motion.nod)
        pose.eyeWidth = 1 + 0.5 * motion.wide
        pose.openness = (1 + 0.43 * motion.wide) * (1 - 0.76 * motion.relax)
        pose.smiling = motion.relax > 0.55
        return pose
    }

    var body: some View {
        Button(action: model.click) {
            face.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(meet.stopping)
        .accessibilityLabel("Talk to Morse")
        .help("Talk to Morse")
    }

    private var face: some View {
        MeetingMotion(feedback: meet.feedback, model: model) { motion in
            MorseFace(
                height: height, expression: meet.state.expression, pose: pose(motion),
                reduceOverride: model.reduceOverride
            )
            .modifier(LitMorse(height: height))
            .dressed(dressed)
            .scaleEffect(
                x: 1 - 0.018 * motion.rise + 0.043 * motion.nod, y: 1 + 0.098 * motion.rise - 0.133 * motion.nod
            )
            .rotationEffect(.radians(-0.155 * motion.tilt - 0.02 * motion.nod))
            .offset(x: -1.03 * motion.tilt * height / 16, y: (3.12 * motion.nod - 3.02 * motion.rise) * height / 16)
        }
        .frame(width: height * 1.36, height: height)
    }
}

struct MeetingMark: View {
    let meet: Pill.Meet
    let model: PillPanel.Model

    var body: some View {
        MeetingMotion(feedback: meet.feedback, model: model) { motion in
            ZStack {
                Circle().fill(Look.markedGlass)
                Circle().strokeBorder(Look.markedRim, lineWidth: 1)
                Circle().fill(Look.markedRim.opacity(motion.accent * 0.32))
                    .frame(width: Look.Space.x12, height: Look.Space.x12)
                    .blur(radius: 3).offset(y: Look.Space.x8)
                Image(systemName: "bookmark.fill").font(Look.bodyMedium)
                    .foregroundStyle(Look.capsuleInk)
                    .scaleEffect(x: 1 + 0.021 * motion.push, y: 1 - 0.073 * motion.push + 0.02 * motion.lift)
                    .offset(y: 1.12 * motion.push - 1.15 * motion.lift)
            }
        }
        .frame(width: Look.Space.x32, height: Look.Space.x32)
    }
}
