import SwiftUI

extension EnvironmentValues {
    var solidAssistantControls: Bool {
        #if DEBUG
            // Offscreen snapshots request Increase Contrast without changing the Mac's settings.
            if Look.snapshotContrast { return true }
        #endif
        return accessibilityReduceTransparency || colorSchemeContrast == .increased
    }
}

extension View {
    func assistantGlass<S: InsettableShape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(AssistantSurface(shape: shape, tint: tint, interactive: interactive))
    }
}

/// Only the floating controls and navigation get this material. Code and
/// diagnostics need a predictable background on every desktop.
private struct AssistantSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.solidAssistantControls) private var solid
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if solid {
            content
                .background(Look.paper, in: shape.inset(by: 1))
                .background(Look.quiet, in: shape)
        } else if #available(macOS 26, *) {
            // A floating panel never becomes key. Keep its tint just inside
            // the native rim so a background window can't wash out the label.
            content
                .background(tint ?? .clear, in: shape.inset(by: 1))
                .glassEffect(.regular.interactive(interactive && !reduceMotion), in: shape)
        } else {
            content
                .background(tint ?? Color.clear, in: shape)
                .background(.regularMaterial, in: shape)
                .overlay { shape.strokeBorder(Look.rule, lineWidth: 0.5).clipShape(shape).allowsHitTesting(false) }
        }
    }
}
