import SwiftUI

/// The stop target stays at the same point as the companion moves. When
/// VoiceOver is active the complete text stays on the accessible bar.
struct ControlDock: View {
    static let width: CGFloat = 478
    private static let closeSpace = Look.Space.x8 + Look.Row.compact + Look.Space.x8
    let display: ControlDisplay
    var resized: (() -> Void)?
    @Environment(\.reducedControlMotion) private var reduced
    @State private var glass: CGSize?
    @State private var envelope: CGSize = .zero

    var body: some View {
        content
            .font(Look.body)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                resize(to: $0)
            }
            // Each button travels with its own end of the glass. Keep
            // expanding content out of the space reserved for Close.
            .frame(width: glass?.width, height: glass?.height, alignment: .trailing)
            .clipped()
            .contentShape(Rectangle())
            .padding(.leading, Self.closeSpace)
            .clipShape(RoundedRectangle(cornerRadius: Look.Radius.xl, style: .continuous))
            .background {
                ControlSurface()
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .leading) {
                ControlDismiss(help: display.closeHelp) { display.send(.close) }
                    .padding(.leading, Look.Space.x8)
            }
            .frame(minWidth: envelope.width + Self.closeSpace, minHeight: envelope.height)
            .onExitCommand { display.send(.close) }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: { _ in
                resized?()
            }
    }

    /// Keep the old window large enough for the shrinking glass. Release
    /// that space immediately on completion, including when motion is off.
    private func resize(to next: CGSize) {
        guard next.width > 0, next.height > 0, glass != next else { return }
        guard glass != nil, !reduced else {
            glass = next
            envelope = next
            return
        }
        envelope = CGSize(width: max(envelope.width, next.width), height: max(envelope.height, next.height))
        withAnimation(.spring(duration: Look.Motion.settle, bounce: 0.045, blendDuration: Look.Motion.swap)) {
            glass = next
        } completion: {
            guard glass == next else { return }
            envelope = next
        }
    }

    @ViewBuilder private var content: some View {
        if display.detached, display.busy || display.listening || display.phase == .success {
            HStack(spacing: Look.Space.x8) {
                Text(display.app.isEmpty ? "Morse" : display.app)
                    .font(Look.label).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 135, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                if display.listening {
                    ControlWave(display: display)
                        .foregroundStyle(Look.recording).scaleEffect(0.72).frame(width: 80)
                }
                ControlActions(display: display, compact: true)
            }
            .foregroundStyle(Look.ink)
            .padding(.trailing, Look.Space.x8).frame(height: 42)
        } else {
            ControlBar(display: display).frame(width: Self.width - Self.closeSpace)
        }
    }

}

/// Leave the command first in the focus order. Close stays discoverable
/// without a second filled button competing with the current action.
private struct ControlDismiss: View {
    let help: String
    let dismiss: () -> Void
    @Environment(\.reducedControlMotion) private var reduced
    @Environment(\.highContrastControlBar) private var highContrast
    @State private var hovering = false

    var body: some View {
        Button(action: dismiss) {
            Image(systemName: "xmark")
                .font(Look.caption)
                .foregroundStyle(Look.ink.opacity(hovering || highContrast ? 0.96 : 0.64))
                .frame(width: Look.Space.x24, height: Look.Space.x24)
                .background {
                    Circle().fill(Look.ink.opacity(hovering ? 0.08 : 0))
                    if highContrast {
                        Circle().strokeBorder(Look.ink.opacity(0.6), lineWidth: 1)
                    }
                }
                .animation(reduced ? nil : .easeOut(duration: Look.Motion.hover), value: hovering)
                .frame(width: Look.Row.compact, height: Look.Row.compact)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close Control")
        .accessibilityHint(help)
        .accessibilitySortPriority(-1)
        .help(help)
        .onHover { hovering = $0 }
    }
}
