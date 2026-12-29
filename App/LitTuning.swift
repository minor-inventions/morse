import SwiftUI

/// How the pixels under melting glass look. Debug builds can change it live: `just run MORSE_TUNE_LIGHT=1`.
@MainActor @Observable final class LitTuning {
    static let shared = LitTuning()

    /// Off is the firm glass with the level meter around it, to compare.
    var melts = true
    /// How far a loud sound pulls red, green and blue apart, in points.
    var split: CGFloat = 0.5
    /// How far past the glass the pixels get, in points.
    var reach: CGFloat = 7
    /// The dark behind each pixel, which shows it over a light page.
    var backing: CGFloat = 0.55
    /// How far a loud sound moves the pixels, in points.
    var ripple: CGFloat = 0.8
    /// How far past its shape the glass fades out, in points.
    var fade: CGFloat = 5
    /// How far the glass hangs below the black, in points. Less hugs the notch.
    var depth: CGFloat = 17
    /// How wide the clear glass is on the sides, at the corners, in points. It narrows to nothing going up.
    var side: CGFloat = 8
    /// How much the page fades just past the edge, so the edge doesn't cut through a line of text, 0...1.
    var veil: CGFloat = 0.5
    /// How much of the page is darkened under the pixels, inside the glass, 0...1.
    var dim: CGFloat = 0.5
    /// How much the light and the soft edge thin out going up the sides, 0...1.
    var taper: CGFloat = 1
    /// How bright the pixels are in a pause, 0...1.
    var rest: CGFloat = 0.42
    /// How much light a voice brings out, 0...2.
    var strength: CGFloat = 1.15
    /// How much more a loud voice does than a quiet one. The levels are made for the bars, where ordinary speech is
    /// already near the top; 1 follows them as they are.
    var contrast: Double = 1.4
    /// How long a sound lingers, in seconds: longer rides the phrase, 0 follows every syllable.
    var linger = 0.35

    /// How strongly the light answers a level, 0...1.
    func answer(_ level: Double) -> Double { pow(min(1, max(0, level)), contrast) }
}

#if DEBUG
    extension LitTuning {
        /// The looks `MORSE_PILL_STAGE` compares.
        func stage(_ name: String) { melts = name != "voice-firm" }
    }

    /// Sliders for `LitTuning`, and made-up speech to watch them with.
    private struct LitTuner: View {
        @Bindable var tuning = LitTuning.shared
        let speak: (Bool) -> Void
        @State private var speaking = false

        var body: some View {
            Form {
                Toggle("Pretend to talk", isOn: $speaking).onChange(of: speaking) { speak(speaking) }
                Toggle("Melting glass", isOn: $tuning.melts)
                row("Strength", $tuning.strength, 0...2)
                row("Loud vs quiet", $tuning.contrast, 1...4)
                row("Linger", $tuning.linger, 0...0.8)
                row("Color split", $tuning.split, 0...3)
                row("Brightness at rest", $tuning.rest, 0...1)
                row("Ripple", $tuning.ripple, 0...6)
                row("Reach", $tuning.reach, 2...30)
                row("Dark behind dots", $tuning.backing, 0...1)
                row("Glass depth", $tuning.depth, 8...34)
                row("Side glass", $tuning.side, 0...14)
                row("Fade past edge", $tuning.veil, 0...1)
                row("Darken behind", $tuning.dim, 0...1)
                row("Glass fade", $tuning.fade, 0...16)
                row("Taper up the sides", $tuning.taper, 0...1)
            }
            .formStyle(.grouped)
            .frame(width: 340)
            .fixedSize()
        }

        private func row<Value: BinaryFloatingPoint>(
            _ name: String, _ value: Binding<Value>, _ range: ClosedRange<Value>
        ) -> some View where Value.Stride: BinaryFloatingPoint {
            LabeledContent(name) {
                Slider(value: value, in: range).frame(width: 140)
                Text(Double(value.wrappedValue), format: .number.precision(.fractionLength(2))).monospacedDigit()
                    .frame(width: 34, alignment: .trailing)
            }
        }
    }

    extension AppModel {
        private static var tuner: NSPanel?
        private static var talking: Task<Void, Never>?

        /// Also `fyi.savi.morse.pill-stage`, object "voice", under `MORSE_PILL_STAGE=1`.
        func watchLightTuning() {
            guard ProcessInfo.processInfo.environment["MORSE_TUNE_LIGHT"] == "1" else { return }
            let panel = NSPanel(
                contentRect: .zero, styleMask: [.titled, .utilityWindow, .nonactivatingPanel], backing: .buffered,
                defer: false)
            panel.title = "Light"
            panel.level = .floating
            panel.contentViewController = NSHostingController(
                rootView: LitTuner { [weak self] in self?.pretendToTalk($0) })
            panel.setFrameTopLeftPoint(CGPoint(x: 40, y: (NSScreen.main?.visibleFrame.maxY ?? 800) - 40))
            panel.orderFrontRegardless()
            Self.tuner = panel
        }

        /// Holds the listening face and feeds it phrases with pauses, at the microphone's own rate. The mic stays off.
        func pretendToTalk(_ on: Bool) {
            Self.talking?.cancel()
            guard on else { return snapshotPillDone() }
            _ = snapshotPill(.listening, level: 0)
            Self.talking = Task { [weak self] in
                let start = Date.now
                while !Task.isCancelled {
                    let time = Date.now.timeIntervalSince(start)
                    self?.pill.level(Self.speech(at: time))
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        }

        private static func speech(at time: Double) -> Double {
            let syllables: [(Double, Double)] = [
                (0.35, 0.7), (0.58, 1), (0.82, 0.55), (1.02, 0.85), (1.3, 0.95), (1.55, 0.5), (1.75, 0.75), (2, 0.35),
                (3, 0.8), (3.22, 1), (3.5, 0.6), (3.72, 0.9), (3.98, 1), (4.3, 0.55), (4.52, 0.8), (4.75, 0.4),
            ]
            let now = time.truncatingRemainder(dividingBy: 6)
            // The first phrase is quiet, the second loud.
            let loud = now < 2.6 ? 0.6 : 1
            return loud
                * min(
                    1,
                    0.03
                        + syllables.reduce(0) { sum, next in
                            sum + next.1 * exp(-pow((now - next.0) / (now < next.0 ? 0.045 : 0.1), 2))
                        })
        }
    }
#endif
