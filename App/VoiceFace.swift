import MorseCompanion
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
    private var symbolCenter: CGFloat { resting ? -6 : -11.5 }
    private var size: CGSize {
        resting ? Look.Voice.resting : Look.Voice.listening
    }

    var body: some View {
        let finish = pill == .handsFree && model.stage.showsFinish
        let peak = Look.Space.x16
        // All bars must draw the same reading, even when it arrives as the pill opens.
        let levels = model.levels
        ZStack {
            PillCompanion(
                expression: listening ? .listening : bright ? .landed : .rest,
                meterPeak: listening ? peak : nil,
                reduceOverride: model.reduceOverride
            )
            .offset(x: 3.75)
            .frame(width: 22, height: peak)
            .scaleEffect(resting ? 0.75 : 1)
            .offset(x: resting ? 0 : 16)
            ForEach(levels.indices, id: \.self) { index in
                let level = levels[index]
                let distance = index - levels.count / 2
                // Keep the cell fixed while the meter opens. A 50 ms sample
                // must never retime its position along the 200 ms opening.
                Color.clear.frame(width: 3, height: peak)
                    .overlay {
                        MeterBar(
                            width: listening ? 3 : 3.75, resting: listening ? 3 : 3.75,
                            range: listening ? peak - 3 : 0, level: level
                        )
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

/// Keep the pill footprint fixed while the companion takes a breath or nods.
struct PillCompanion: View {
    let expression: CompanionExpression
    var meterPeak: CGFloat?
    var reduceOverride: Bool?

    var body: some View {
        let height = meterPeak.map { MorseFace.height(matchingMeter: $0) } ?? 11
        MorseFace(height: height, expression: expression, reduceOverride: reduceOverride)
            .frame(width: meterPeak == nil ? 14.5 : nil)
            .accessibilityHidden(true)
    }
}
