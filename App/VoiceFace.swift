import MorseCore
import SwiftUI

/// The companion stays on the right. Its dot opens into a listening meter
/// or a bubble with the sound of Morse’s reply cut out of it.
struct VoiceFace: View {
    let model: PillPanel.Model
    let face: Pill.Face
    let pill: Pill
    let bright: Bool

    private var resting: Bool { face == .mark }
    private var playback: Bool { face == .speaking }
    private var askingForAccessibility: Bool { listening && model.asking }
    private var listening: Bool { face == .voice }
    private var symbolCenter: CGFloat { resting ? -6 : -10 }
    private var size: CGSize {
        if resting { return Look.Voice.resting }
        return playback ? Look.Voice.speaking : Look.Voice.listening
    }

    var body: some View {
        let finish = pill == .handsFree && model.stage.showsFinish
        // All bars must draw the same reading, even when it arrives as the pill opens.
        let levels = model.levels
        ZStack {
            // Crop the dot from the 22 × 16 template. The middle bar draws it.
            Mark.idle.view(height: Look.Space.x16)
                .mask { Rectangle().offset(x: 6.5) }
                .scaleEffect(resting ? 0.75 : 1)
                .offset(x: resting ? 0 : playback ? 5.5 : 14)
                .accessibilityHidden(true)
            if playback {
                replyBubble(samples: levels.suffix(3))
                    .offset(x: -8)
                    .accessibilityHidden(true)
            } else {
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
                .accessibilityHint(askingForAccessibility ? "Finish asking your question" : "Finish dictating")
            }
        }
        .foregroundStyle(Look.capsuleInk)
        .frame(width: size.width, height: size.height)
        .opacity(resting && !bright ? 0.65 : pill == .followUp ? 0.4 : 1)
        .accessibilityElement(children: pill == .handsFree ? .contain : .ignore)
        .accessibilityLabel(label)
        .accessibilityHint(playback ? "Press Escape to stop" : "")
    }

    /// The bubble sits above the companion’s cheek. The last three playback
    /// samples cut through its ink and settle into dots between words.
    private func replyBubble(samples: ArraySlice<Double>) -> some View {
        ZStack {
            Path { bubble in
                bubble.move(to: CGPoint(x: 7.5, y: 0.5))
                bubble.addCurve(
                    to: CGPoint(x: 14.5, y: 5.35), control1: CGPoint(x: 11.8, y: 0.5),
                    control2: CGPoint(x: 14.5, y: 2.45))
                bubble.addQuadCurve(to: CGPoint(x: 14.1, y: 7.05), control: CGPoint(x: 14.5, y: 6.15))
                bubble.addQuadCurve(to: CGPoint(x: 16.72, y: 9.14), control: CGPoint(x: 14.84, y: 8.44))
                bubble.addQuadCurve(to: CGPoint(x: 16.66, y: 9.76), control: CGPoint(x: 17.34, y: 9.47))
                bubble.addQuadCurve(to: CGPoint(x: 11.9, y: 9.47), control: CGPoint(x: 14.42, y: 10.35))
                bubble.addCurve(
                    to: CGPoint(x: 7.5, y: 10.5), control1: CGPoint(x: 10.8, y: 10.14),
                    control2: CGPoint(x: 9.28, y: 10.5))
                bubble.addCurve(
                    to: CGPoint(x: 0.5, y: 5.5), control1: CGPoint(x: 3.24, y: 10.5), control2: CGPoint(x: 0.5, y: 8.58)
                )
                bubble.addCurve(
                    to: CGPoint(x: 7.5, y: 0.5), control1: CGPoint(x: 0.5, y: 2.42), control2: CGPoint(x: 3.24, y: 0.5))
                bubble.closeSubpath()
            }
            ForEach(samples.indices, id: \.self) { index in
                let level = samples[index]
                Capsule()
                    .frame(width: 1.75, height: 1.75 + 4.25 * level)
                    .offset(x: CGFloat(index - samples.startIndex) * 3 - 4.5, y: -2.5)
                    .animation(model.motion.shape == nil ? nil : .linear(duration: 0.05), value: level)
                    .blendMode(.destinationOut)
            }
        }
        .frame(width: 18, height: Look.Space.x16)
        .compositingGroup()
    }

    private var label: String {
        if resting { return "Morse" }
        if playback { return "Morse is speaking" }
        if pill == .followUp { return "Morse is listening for a follow-up" }
        if askingForAccessibility {
            return pill == .handsFree
                ? "Morse is listening for a question hands-free" : "Morse is listening for a question"
        }
        return pill == .handsFree ? "Morse is listening hands-free" : "Morse is listening"
    }
}
