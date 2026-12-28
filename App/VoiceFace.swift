import MorseCompanion
import MorseShell
import SwiftUI

/// Keep the pill footprint fixed while the companion takes a breath or nods.
struct PillCompanion: View {
    let expression: CompanionExpression
    var reduceOverride: Bool?

    var body: some View {
        MorseFace(height: 11, expression: expression, reduceOverride: reduceOverride)
            .modifier(LitMorse(height: 11))
            .frame(width: 14.5)
            .accessibilityHidden(true)
    }
}

/// Keep the same face through rest, hover, transcription and successful insertion.
struct DesktopCompanion: View {
    enum State { case asleep, awake, processing, inserted }
    let state: State
    let reduced: Bool?
    /// A coding agent waits (docs/design/pill-motion.md, "Something's waiting"). Only the
    /// sleeping mark shows it: the orange dot, and the eyes open once onto it until it clears.
    var agents = IdleMorse.Agents()
    /// The pill just opened under the pointer.
    var greets = false
    @Environment(\.solidAssistantControls) private var solid
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// One more for each "needs you" glance: the eyes pop once as they open.
    @SwiftUI.State private var pops = 0

    private typealias Tuning = IdleMorse.Tuning
    private let fade = IdleMorse.Tuning.Waiting.fade

    private var waiting: Bool { state == .asleep && agents.waiting }
    /// Nothing to notice: small and faint. Not under his party hat, which needs the room.
    private var small: Bool { state == .asleep && !waiting && SpecialDays.shared.today != .newYear }
    private var height: CGFloat { small ? 10 : 15 }
    private var expression: CompanionExpression {
        switch state {
        case .processing: .thinking
        case .inserted: .landed
        case .asleep, .awake: .rest
        }
    }
    /// Reduce Motion: the dot only, the eyes stay shut.
    private var looking: Bool { waiting && !(reduced ?? reduceMotion) }

    private func pose(_ pop: CGFloat) -> CompanionPose {
        var pose = CompanionPose()
        pose.closed = state == .asleep && !looking
        pose.smiling = state == .inserted
        if looking {
            // In the face's own 25 × 18.5 drawing: toward the dot on his left, a little down.
            pose.gaze = CGSize(width: -2.8, height: 1)
            pose.openness = pop
        }
        return pose
    }

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            KeyframeAnimator(initialValue: CGFloat(1), trigger: pops) { pop in
                Hello(greets: greets, reduced: reduced ?? reduceMotion) { beat in
                    MorseFace(
                        height: height, expression: expression, pose: pose(pop).widened(beat.eyes),
                        reduceOverride: reduced)
                }
            } keyframes: { _ in
                // The waking pop, once, as the eyes finish opening.
                KeyframeTrack {
                    LinearKeyframe(1, duration: Tuning.opening)
                    CubicKeyframe(1 + Tuning.Waiting.pillPop, duration: Tuning.popTime / 2)
                    CubicKeyframe(1, duration: Tuning.popTime / 2)
                }
            }
            .animation(
                reduced ?? reduceMotion ? nil : .easeInOut(duration: looking ? Tuning.opening : Tuning.closing),
                value: looking
            )
            .modifier(LitMorse(height: height))
            .opacity(small && !solid ? 0.6 : 1)
            // Only the idle mark: the other states have a check or words right beside him.
            .dressed(state == .asleep)
            .overlay {
                if waiting {
                    Circle().fill(Look.waitingDot)
                        .frame(width: Look.dotSize, height: Look.dotSize)
                        .offset(x: -15 * Tuning.Waiting.dotOffset)
                        .transition(.opacity.animation(reduced ?? reduceMotion ? nil : .easeOut(duration: fade)))
                }
            }
            if state == .inserted {
                Image(systemName: "checkmark").font(Look.bodyMedium)
            }
        }
        // Room for the dot on his left inside the small capsule: the two sit a little right of centre.
        .offset(x: waiting ? Tuning.Waiting.pillShift : 0)
        .animation(reduced ?? reduceMotion ? nil : .easeInOut(duration: Tuning.opening), value: waiting)
        .frame(width: size.width, height: size.height)
        .litInk(else: Look.capsuleInk)
        .onChange(of: agents.glance) { if agents.pops && looking { pops += 1 } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state == .inserted ? "Text inserted" : "Morse")
        .accessibilityHidden(state == .processing || state == .awake)
    }

    /// The bottom pill's idle mark: asleep, or bright after a paste, with any agent waiting.
    static func mark(_ model: PillPanel.Model, bright: Bool) -> DesktopCompanion {
        DesktopCompanion(
            state: bright ? .inserted : .asleep, reduced: model.reduceOverride, agents: model.idleSleep.agents)
    }

    private var size: CGSize {
        switch state {
        case .asleep: small ? Look.Voice.resting : Look.Voice.notice
        case .inserted: CGSize(width: 76, height: 35)
        case .awake, .processing: CGSize(width: 21, height: 15)
        }
    }
}
