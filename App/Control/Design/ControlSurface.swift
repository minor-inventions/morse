import SwiftUI

extension EnvironmentValues {
    // A host can request a stricter presentation for an offscreen rendering.
    // It can never turn off a system accessibility setting.
    @Entry var staticControlBar = false
    var highContrastControlBar: Bool { staticControlBar || colorSchemeContrast == .increased }
    /// Keep text and action fills opaque when the backdrop can't be relied on.
    var solidControlBar: Bool {
        highContrastControlBar || accessibilityReduceTransparency
    }
    var reducedControlMotion: Bool { staticControlBar || accessibilityReduceMotion }
}

/// One stationary piece of glass. Only the content in front of it follows the
/// microphone so the Mac never has to rebuild its backdrop at audio cadence.
struct ControlSurface: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.solidControlBar) private var solid
    private let shape = RoundedRectangle(cornerRadius: Look.Radius.xl, style: .continuous)

    var body: some View {
        if solid {
            shape.fill(Look.paper)
                .overlay(shape.strokeBorder(Look.ink.opacity(0.65), lineWidth: 1))
        } else if #available(macOS 26, *) {
            // Keep just enough ink behind the content to read over a window of
            // the opposite appearance, even while the target app remains active.
            shape.inset(by: 1)
                .fill(Look.paper.opacity(scheme == .dark ? 0.635 : 0.47))
                .glassEffect(.regular, in: shape)
                .environment(\.appearsActive, true)
        } else {
            shape.fill(Look.paper.opacity(0.62))
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Look.ink.opacity(0.18), lineWidth: 0.75))
        }
    }
}

/// Small light pools under the voice and stop button, driven by actual recent
/// audio. The light is still in Reduce Motion and absent on solid backgrounds.
struct ControlLight: View {
    let display: ControlDisplay
    @Environment(\.colorScheme) private var scheme
    let radius: CGFloat
    @Environment(\.reducedControlMotion) private var reduced
    @Environment(\.solidControlBar) private var solid

    var body: some View {
        if !solid {
            let energy = reduced ? 0.3 : display.recentLevel
            RadialGradient(
                colors: [Look.recording, Look.recording.opacity(0)], center: .center,
                startRadius: radius * 0.17, endRadius: radius
            )
            .frame(width: radius * 2, height: radius * 2)
            .opacity((scheme == .dark ? 0.19 : 0.14) + energy * (scheme == .dark ? 0.26 : 0.21))
            .animation(reduced ? nil : .linear(duration: 0.09), value: energy)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
