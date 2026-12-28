import MorseShell
import SwiftUI

/// The same controls serve a chat draft and the nonactivating desktop pill.
struct DictationControls: View {
    let model: PillPanel.Model
    let listening: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.lit) private var lit

    var body: some View {
        let id = model.takeID
        HStack(spacing: Look.Space.x12) {
            Button {
                if let id { model.discardTake(id) }
            } label: {
                Image(systemName: "xmark").font(Look.bodyMedium)
                    .frame(width: ComposeInset.action, height: ComposeInset.action)
                    .litGlass(ComposeInset.action / 2) { Circle().fill(Look.capsuleInk.opacity(0.08)) }
                    .contentShape(Circle())
            }.help("Cancel dictation").accessibilityLabel("Cancel dictation")
            let still = reduced || model.reduceOverride == true
            // One trace throughout, so the bars settle into the dots.
            if lit != nil {
                LitTrace(levels: model.levels, listening: listening, still: still).frame(height: ComposeInset.action)
            } else if listening {
                VoiceTrace(levels: model.levels, still: still).frame(height: ComposeInset.action)
            }
            if listening {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let elapsed = max(0, model.listeningSince.duration(to: .now).components.seconds)
                    let duration = String(format: "%lld:%02lld", elapsed / 60, elapsed % 60)
                    Text(duration)
                        .font(Look.detailLabel).monospacedDigit().fixedSize()
                        .accessibilityLabel("Recording duration").accessibilityValue(Text(duration))
                }
                Button {
                    if let id { model.finishTake(id) }
                } label: {
                    Image(systemName: "stop.fill").font(Look.bodyMedium)
                        .litInk(.ready, else: Look.capsule)
                        .frame(width: ComposeInset.action, height: ComposeInset.action)
                        .litGlass(ComposeInset.action / 2, .ready) { Circle().fill(Look.capsuleInk) }
                        .contentShape(Circle())
                }.help("Finish dictating").accessibilityLabel("Finish dictating")
            } else if lit != nil {
                Text("Transcribing…").font(Look.callout).fixedSize()
                // In the notch Morse is already up beside the camera.
                if !model.atTop {
                    DesktopCompanion(state: .processing, reduced: model.reduceOverride).padding(
                        .trailing, Look.Space.x8)
                }
            } else {
                HStack(spacing: Look.Space.x8) {
                    Image(systemName: "ellipsis").accessibilityHidden(true)
                    Text("Transcribing…").font(Look.callout).fixedSize()
                    if !model.atTop { DesktopCompanion(state: .processing, reduced: model.reduceOverride) }
                }.frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.plain).foregroundStyle(Look.capsuleInk)
    }
}

/// Interpolate the existing microphone samples across the field. No additional audio capture.
private struct VoiceTrace: View {
    let levels: [Double]
    let still: Bool

    var body: some View {
        Canvas { context, size in
            guard levels.count > 1 else { return }
            let count = max(2, Int(size.width / 5))
            for i in 0..<count {
                let t = Double(i) / Double(count - 1)
                let position = t * Double(levels.count - 1)
                let j = min(Int(position), levels.count - 2)
                let level =
                    still ? 0.42 : levels[j] + (levels[j + 1] - levels[j]) * (position - Double(j))
                let h = 3 + min(1, max(0, level)) * 24 * sin(.pi * t)
                let rect = CGRect(x: t * (size.width - 2.5), y: (size.height - h) / 2, width: 2.5, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: rect.width / 2), with: .color(Look.capsuleInk))
            }
        }
        .allowsHitTesting(false)
        .accessibilityLabel("Listening")
    }
}
