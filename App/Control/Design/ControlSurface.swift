import SwiftUI

extension EnvironmentValues {
    /// Keep text and action fills opaque when the backdrop can't be relied on.
    var solidControlBar: Bool { accessibilityReduceTransparency || colorSchemeContrast == .increased }
}

/// One stationary piece of glass. Only the content in front of it follows the
/// microphone so the Mac never has to rebuild its backdrop at audio cadence.
struct ControlSurface: View {
    let palette: ControlPalette
    @Environment(\.solidControlBar) private var solid
    private let shape = RoundedRectangle(cornerRadius: 25, style: .continuous)

    var body: some View {
        if solid {
            shape.fill(palette.surface)
                .overlay(shape.strokeBorder(palette.ink.opacity(0.65), lineWidth: 1))
        } else if #available(macOS 26, *) {
            // Keep just enough ink behind the content to read over a window of
            // the opposite appearance, even while the target app remains active.
            shape.inset(by: 1)
                .fill(palette.surface.opacity(palette.dark ? 0.49 : 0.43))
                .glassEffect(.regular, in: shape)
                .environment(\.appearsActive, true)
        } else {
            shape.fill(palette.surface.opacity(0.62))
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(palette.ink.opacity(0.18), lineWidth: 0.75))
        }
    }
}

/// Small light pools under the voice and stop button, driven by actual recent
/// audio. The light is still in Reduce Motion and absent on solid backgrounds.
struct ControlLight: View {
    let display: ControlDisplay
    let palette: ControlPalette
    let radius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.solidControlBar) private var solid

    var body: some View {
        if !solid {
            let energy = reduced ? 0.3 : (display.levels.suffix(4).max() ?? 0)
            RadialGradient(
                colors: [palette.record, palette.record.opacity(0)], center: .center,
                startRadius: radius * 0.17, endRadius: radius
            )
            .frame(width: radius * 2, height: radius * 2)
            .opacity((palette.dark ? 0.19 : 0.14) + energy * (palette.dark ? 0.26 : 0.21))
            .animation(reduced ? nil : .linear(duration: 0.09), value: energy)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
