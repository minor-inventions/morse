import SwiftUI

extension EnvironmentValues {
    var solidAssistantControls: Bool {
        #if DEBUG
            // Offscreen snapshots request Increase Contrast without changing the Mac's settings.
            if Look.snapshotContrast { return true }
        #endif
        return accessibilityReduceTransparency || colorSchemeContrast == .increased
    }

    /// A charcoal action on light glass, a pale one on dark glass.
    var assistantAction: Color {
        (colorScheme == .dark ? Color.white : .black).opacity(solidAssistantControls ? 1 : 0.84)
    }

    var assistantActionLabel: Color { colorScheme == .dark ? .black : .white }
}

/// Group neighboring controls into one sampling pass. Keep a gap between
/// independent actions so their outlines stay distinct at rest.
struct AssistantGlassGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 6) { content }
        } else {
            content
        }
    }
}

extension View {
    func assistantGlass<S: InsettableShape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(AssistantSurface(shape: shape, tint: tint, interactive: interactive))
    }

    func reviewButton(prominent: Bool = false) -> some View {
        buttonStyle(ReviewGlassButton(prominent: prominent))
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

/// Keep the label and its contrasting fill together in inactive windows and
/// with Reduce Transparency. Only the backing material changes.
private struct ReviewGlassButton: ButtonStyle {
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size
    @Environment(\.assistantAction) private var action
    @Environment(\.assistantActionLabel) private var label

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(prominent ? Look.bodyStrong : Look.bodyMedium)
            .foregroundStyle(prominent ? label : Color.primary)
            .padding(.horizontal, size == .large ? 16 : 12)
            .frame(minHeight: size == .large ? 32 : 26)
            .contentShape(Capsule())
            .background(prominent ? action : .clear, in: Capsule().inset(by: 1))
            .assistantGlass(in: Capsule(), interactive: enabled)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(enabled ? 1 : 0.5)
    }
}
