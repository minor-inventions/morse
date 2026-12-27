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

    private var pose: CompanionPose {
        var pose = CompanionPose()
        pose.closed = state == .asleep
        pose.smiling = state == .inserted
        return pose
    }

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            MorseFace(
                height: 15, expression: state == .processing ? .thinking : .rest,
                pose: pose, reduceOverride: reduced
            )
            .modifier(LitMorse(height: 15))
            // Only the idle mark: the other states have a check or words right beside him.
            .dressed(state == .asleep)
            if state == .inserted {
                Image(systemName: "checkmark").font(Look.bodyMedium)
            }
        }
        .frame(width: size.width, height: size.height)
        .litInk(else: Look.capsuleInk)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state == .inserted ? "Text inserted" : "Morse")
        .accessibilityHidden(state == .processing || state == .awake)
    }

    private var size: CGSize {
        switch state {
        case .asleep: Look.Voice.resting
        case .inserted: CGSize(width: 76, height: 35)
        case .awake, .processing: CGSize(width: 21, height: 15)
        }
    }
}
