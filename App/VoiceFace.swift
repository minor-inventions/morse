import MorseCore
import SwiftUI

/// The idle and listening faces share an identity. The meter spreads out
/// from behind the companion as the capsule opens.
struct VoiceFace: View {
    let model: PillPanel.Model
    let face: Pill.Face
    let pill: Pill
    let bright: Bool

    private var resting: Bool { face == .mark }
    private var playback: Bool { face == .speaking }
    private var askingForAccessibility: Bool { face == .voice && model.asking }
    private var size: CGSize {
        if resting { return Look.Voice.resting }
        return playback ? Look.Voice.speaking : Look.Voice.listening
    }

    var body: some View {
        let finish = pill == .handsFree && model.stage.showsFinish
        ZStack {
            // Mask off the template dot so a single dot travels with the meter.
            Mark.idle.view(height: Look.Space.x12)
                .mask { Rectangle().offset(x: 5) }
                .opacity(resting ? 1 : 0)
                .accessibilityHidden(true)
            // Match the dot and head of the 22 × 16 template at 75% size.
            Circle()
                .frame(width: resting ? 3.75 : 5, height: resting ? 3.75 : 5)
                .offset(x: resting ? -6 : playback ? 19 : -19)
            ForEach(model.levels.indices, id: \.self) { index in
                let level = model.levels[index]
                // Keep the cell fixed while the meter opens. A 50 ms sample
                // must never retime its position along the 200 ms opening.
                Color.clear.frame(width: 3, height: Look.Space.x16)
                    .overlay {
                        Capsule()
                            .frame(width: resting ? 2 : 3, height: resting ? 2 : 3 + 13 * level)
                            .animation(
                                resting || model.motion.shape == nil ? nil : .linear(duration: 0.05), value: level)
                    }
                    .geometryGroup()
                    .offset(x: position(index))
            }
            .opacity(resting || finish ? 0 : 1)
            if pill == .handsFree {
                Button(action: model.click) {
                    Text("Finish")
                        .font(Look.callout)
                        .opacity(finish ? 1 : 0)
                        .offset(x: Look.Space.x6)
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

    private func position(_ index: Int) -> CGFloat {
        if resting { return 2.8 + CGFloat(index - 3) * 1.5 }
        return (playback ? -5 : 5) + CGFloat(index - 3) * 5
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
