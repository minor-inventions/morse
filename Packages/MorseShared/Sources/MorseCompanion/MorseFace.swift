import MorseDesign
import SwiftUI

extension EnvironmentValues {
    /// A widget can snapshot an animation mid-breath. Keep its settled pose and
    /// let updates to the expression and sound bars drive the motion instead.
    @Entry public var companionGesturesEnabled = true
}

/// Draw in the Mac sidebar's coordinates, then scale the entire character together.
/// Duo turns just the capsule so his eyes and gestures stay upright.
public struct MorseFace: View {
    /// Match the short side to the meter at full volume, even when Duo turns the body upright.
    public nonisolated static func height(matchingMeter peak: CGFloat, vertical: Bool = false) -> CGFloat {
        let shortSide = peak.rounded(.up)
        return vertical ? shortSide * MorseBrand.head.width / MorseBrand.head.height : shortSide
    }

    private let geometry: CompanionGeometry
    private let expression: CompanionExpression
    private let beat: CompanionBeat
    private let pose: CompanionPose
    private let blinks: Bool
    private let reduceOverride: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.companionGesturesEnabled) private var gestures
    @State private var accent = CompanionExpression.rest
    @State private var blinking = false

    public init(
        height: CGFloat = MorseBrand.head.height, vertical: Bool = false,
        expression: CompanionExpression = .rest, beat: CompanionBeat = CompanionBeat(),
        pose: CompanionPose = CompanionPose(), blinks: Bool = false, reduceOverride: Bool? = nil
    ) {
        geometry = CompanionGeometry(height: height, vertical: vertical)
        self.expression = expression
        self.beat = beat
        self.pose = pose
        self.blinks = blinks
        self.reduceOverride = reduceOverride
    }

    @ViewBuilder private var eyes: some View {
        if pose.smiling {
            Path { path in
                for x: CGFloat in [4, 11] {
                    path.move(to: CGPoint(x: x - 2, y: 6))
                    path.addQuadCurve(to: CGPoint(x: x + 2, y: 6), control: CGPoint(x: x, y: 1.5))
                }
            }
            .stroke(style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
            .frame(width: 15, height: 10)
        } else if let spin = beat.spin {
            HStack(spacing: 2) {
                ForEach(0..<2) { _ in
                    Path { path in
                        path.move(to: CGPoint(x: 3, y: 3))
                        for step in 1...40 {
                            let angle = Double(step) * .pi / 16
                            let radius = Double(step) * 0.075
                            path.addLine(to: CGPoint(x: 3 + radius * cos(angle), y: 3 + radius * sin(angle)))
                        }
                    }
                    .stroke(style: StrokeStyle(lineWidth: 1.35, lineCap: .round))
                    .frame(width: 6, height: 6)
                    .rotationEffect(.radians(spin))
                }
            }
        } else {
            let width = pose.closed ? 4.5 : 2.5 * pose.eyeWidth
            let height = pose.closed || blinking || nod ? 1.6 : (inhale ? 7 : 5.75) * pose.openness
            let lid = pose.closed || blinking || nod ? 0 : min(1, max(0, pose.lid))
            HStack(spacing: 0) {
                Capsule().frame(width: width, height: height).frame(width: 7)
                Capsule()
                    .frame(width: 4.5 + (width - 4.5) * beat.wink, height: 1.7 + (height - 1.7) * beat.wink)
                    .frame(width: 7)
            }
            // The lid: the eyes' top cut off flat, their round bottoms kept.
            .mask(alignment: .bottom) { Rectangle().frame(height: height * (1 - lid)) }
            .scaleEffect(x: pose.mirrored ? -1 : 1, y: 1)
            .offset(pose.gaze ?? (reduced ? .zero : gaze.gaze))
            .animation(
                reduced ? nil : gaze == .thinking ? .easeOut(duration: 0.2) : .spring(duration: 0.35), value: gaze)
        }
    }

    // A widget needs the final pose immediately, even on its first frame.
    private var gaze: CompanionExpression {
        gestures && expression == .thinking && accent != .thinking ? .rest : expression
    }

    private var reduced: Bool { reduceOverride ?? reduceMotion }
    private var inhale: Bool { expression == .listening && accent == .listening && !reduced }
    private var nod: Bool { expression == .landed && accent == .landed && !reduced }

    public var body: some View {
        let cue: CompanionExpression = reduced ? .rest : expression
        let speaking = cue == .speaking
        let canBlink = gestures && blinks && !reduced && beat.wink == 1 && beat.tilt == 0
        let size = geometry.size
        Capsule()
            .frame(width: size.width, height: size.height)
            .overlay { eyes.blendMode(.destinationOut) }
            .compositingGroup()
            .scaleEffect(x: inhale ? 0.96 : 1, y: inhale ? 1.12 : nod ? 0.88 : 1)
            .rotationEffect(.degrees(beat.tilt + (speaking ? -7 : 0)))
            .offset(y: beat.lift + (inhale ? -1 : nod ? 1.5 : speaking ? -0.5 : 0))
            .scaleEffect(geometry.scale)
            .frame(width: size.width * geometry.scale, height: size.height * geometry.scale)
            .task(id: canBlink) {
                blinking = false
                guard canBlink else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(Double.random(in: 5...10)))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeIn(duration: 0.065)) { blinking = true }
                    try? await Task.sleep(for: .milliseconds(85))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.11)) { blinking = false }
                }
            }
            .task(id: gestures ? cue : .rest) {
                accent = .rest
                guard gestures else { return }
                if cue == .thinking {
                    // Ignore short waits even when the view first appears while thinking.
                    try? await Task.sleep(for: .milliseconds(550))
                    if !Task.isCancelled { accent = .thinking }
                    return
                }
                guard cue == .listening || cue == .landed else { return }
                if cue == .landed { try? await Task.sleep(for: .milliseconds(90)) }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: cue == .landed ? 0.09 : 0.13)) { accent = cue }
                try? await Task.sleep(for: .milliseconds(cue == .landed ? 95 : 135))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: cue == .landed ? 0.13 : 0.19)) { accent = .rest }
            }
    }
}
