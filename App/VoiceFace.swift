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
            // Crop the dot from the 22 × 16 template. The middle bar draws it.
            Mark.idle.view(height: Look.Space.x16)
                .mask { Rectangle().offset(x: 6.5) }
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
