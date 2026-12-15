import MorseCore
import SwiftUI

/// The idle and listening faces share an identity. The dot stays on its side
/// while seven overlapping pieces of the dash spread into independent bars.
struct VoiceFace: View {
    let model: PillPanel.Model
    let face: Pill.Face
    let pill: Pill
    let bright: Bool

    private var resting: Bool { face == .mark }
    private var playback: Bool { face == .speaking }
    private var asking: Bool { face == .voice && model.asking }
    private var size: CGSize {
        if resting { return Look.Voice.resting }
        return playback ? Look.Voice.speaking : Look.Voice.listening
    }

    var body: some View {
        let finish = pill == .handsFree && model.stage.showsFinish
        ZStack {
            // The resting geometry follows the 22 × 16 brand mark at half size.
            Circle()
                .fill(.white)
                .frame(width: resting ? 2.35 : 5, height: resting ? 2.35 : 5)
                .offset(x: resting ? -4.25 : playback ? 19 : -19)
            if asking {
                Circle().fill(.white).frame(width: 4, height: 4).offset(x: -26)
            }
            ForEach(model.levels.indices, id: \.self) { index in
                let level = model.levels[index]
                // Keep the cell fixed while the dash expands. A 50 ms sample
                // must never retime its position along the 200 ms opening.
                Color.clear.frame(width: 3, height: Look.Space.x16)
                    .overlay {
                        Capsule()
                            .fill(.white)
                            .frame(width: resting ? 2 : 3, height: resting ? 2 : 3 + 13 * level)
                            .animation(
                                resting || model.motion.shape == nil ? nil : .linear(duration: 0.05), value: level)
                    }
                    .geometryGroup()
                    .offset(x: position(index))
            }
            .opacity(finish ? 0 : 1)
            if pill == .handsFree {
                Button(action: model.click) {
                    Text("Finish")
                        .font(Look.callout)
                        .foregroundStyle(.white)
                        .opacity(finish ? 1 : 0)
                        .offset(x: Look.Space.x6)
                        .frame(width: size.width, height: size.height)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Finish")
                .accessibilityHint(asking ? "Finish asking your question" : "Finish dictating")
            }
        }
        .frame(width: size.width, height: size.height)
        .opacity(resting && !bright ? 0.65 : pill == .followUp ? 0.4 : 1)
        .accessibilityElement(children: pill == .handsFree ? .contain : .ignore)
        .accessibilityLabel(label)
        .accessibilityHint(playback ? "Press Escape to stop" : "")
    }

    private func position(_ index: Int) -> CGFloat {
        if resting { return -0.65 + CGFloat(index) * 5.15 / 6 }
        return (playback ? -5 : 5) + CGFloat(index - 3) * 5
    }

    private var label: String {
        if resting { return "Morse" }
        if playback { return "Morse is speaking" }
        if pill == .followUp { return "Morse is listening for a follow-up" }
        if asking {
            return pill == .handsFree
                ? "Morse is listening for a question hands-free" : "Morse is listening for a question"
        }
        return pill == .handsFree ? "Morse is listening hands-free" : "Morse is listening"
    }
}
