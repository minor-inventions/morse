import MorseShell
import SwiftUI

/// The companion stays on the right. Its dot opens into a listening meter.
struct VoiceFace: View {
    let model: PillPanel.Model
    let face: Pill.Face
    let pill: Pill
    let bright: Bool

    private var resting: Bool { face == .mark }
    private var listening: Bool { face == .voice }
    private var symbolCenter: CGFloat { resting ? -6 : -10 }
    private var size: CGSize {
        resting ? Look.Voice.resting : Look.Voice.listening
    }

    var body: some View {
        let finish = pill == .handsFree && model.stage.showsFinish
        // All bars must draw the same reading, even when it arrives as the pill opens.
        let levels = model.levels
        ZStack {
            PillCompanion(
                expression: listening ? .listening : bright ? .landed : .rest,
                reduceOverride: model.reduceOverride
            )
            .offset(x: 3.75)
            .frame(width: 22, height: 16)
            .scaleEffect(resting ? 0.75 : 1)
            .offset(x: resting ? 0 : 14)
            .accessibilityHidden(true)
            ForEach(levels.indices, id: \.self) { index in
                let level = levels[index]
                let distance = index - levels.count / 2
                // Keep the cell fixed while the meter opens. A 50 ms sample
                // must never retime its position along the 200 ms opening.
                Color.clear.frame(width: 3, height: Look.Space.x16)
                    .overlay {
                        Capsule()
                            .frame(width: listening ? 3 : 3.75, height: listening ? 3 + 13 * level : 3.75)
                            .animation(
                                !listening || model.motion.shape == nil ? nil : .linear(duration: 0.05),
                                value: level)
                    }
                    .geometryGroup()
                    .offset(x: symbolCenter + (listening ? CGFloat(distance) * 5 : 0))
                    .opacity(finish || (resting && distance != 0) ? 0 : 1)
            }
            if pill == .handsFree {
                Button(action: model.click) {
                    Text("Finish")
                        .font(Look.callout)
                        .opacity(finish ? 1 : 0)
                        .offset(x: symbolCenter)
                        .frame(width: size.width, height: size.height)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Finish")
                .accessibilityHint("Finish dictating")
            }
        }
        .foregroundStyle(Look.capsuleInk)
        .frame(width: size.width, height: size.height)
        .opacity(resting && !bright ? 0.65 : 1)
        .accessibilityElement(children: pill == .handsFree ? .contain : .ignore)
        .accessibilityLabel(label)
    }

    private var label: String {
        if resting { return "Morse" }
        return pill == .handsFree ? "Morse is listening hands-free" : "Morse is listening"
    }
}

/// The same 14.5 × 11 pt head and cutouts as scripts/brand.swift. Keep the
/// footprint fixed so a glance never resizes the pill or moves the live meter.
struct PillCompanion: View {
    enum Expression { case rest, listening, thinking, speaking, landed }
    private static let eyeGap: CGFloat = 3  // Template eye centers are five points apart.

    let expression: Expression
    var reduceOverride: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var accent = Expression.rest

    var body: some View {
        let cue: Expression = (reduceOverride ?? reduceMotion) ? .rest : expression
        let inhale = cue == .listening && accent == cue
        let glance = cue == .thinking && accent == cue
        let nod = cue == .landed && accent == cue
        let speaking = cue == .speaking
        Capsule()
            .frame(width: 14.5, height: 11)
            .overlay {
                HStack(spacing: Self.eyeGap) {
                    Capsule()
                    Capsule()
                }
                .frame(width: 7, height: nod ? 1.5 : inhale ? 5.5 : 4)
                .offset(x: glance ? -0.75 : 0.75, y: glance ? -1.5 : nod ? 0.75 : 0)
                .blendMode(.destinationOut)
            }
            .compositingGroup()
            .scaleEffect(x: inhale ? 0.96 : 1, y: inhale ? 1.12 : nod ? 0.88 : 1)
            .rotationEffect(.degrees(speaking ? -7 : 0))
            .offset(y: inhale ? -1 : nod ? 1.5 : speaking ? -0.5 : 0)
            .accessibilityHidden(true)
            .task(id: cue) {
                accent = .rest
                guard cue != .rest, cue != .speaking else { return }
                // Ignore short waits. Let the bright mark emerge before it nods.
                let delay = cue == .thinking ? 550 : cue == .landed ? 90 : 0
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: attackDuration(cue))) { accent = cue }
                guard cue != .thinking else { return }
                try? await Task.sleep(for: .milliseconds(cue == .landed ? 95 : 135))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: cue == .landed ? 0.13 : 0.19)) { accent = .rest }
            }
    }

    private func attackDuration(_ cue: Expression) -> Double {
        switch cue {
        case .thinking: 0.2
        case .landed: 0.09
        default: 0.13
        }
    }
}
