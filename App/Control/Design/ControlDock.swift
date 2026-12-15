import SwiftUI

/// The stop target stays at the same point as the companion moves. When
/// VoiceOver is active the complete text stays on the accessible bar.
struct ControlDock: View {
    let display: ControlDisplay
    var resized: (() -> Void)?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.reducedControlMotion) private var reduced
    @State private var glass: CGSize?
    @State private var envelope: CGSize = .zero
    private var palette: ControlPalette { ControlPalette(dark: scheme == .dark) }

    var body: some View {
        content
            .fixedSize()
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                resize(to: $0)
            }
            .background {
                ControlSurface(palette: palette)
                    .frame(width: glass?.width, height: glass?.height)
                    .allowsHitTesting(false)
            }
            .frame(minWidth: envelope.width, minHeight: envelope.height)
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
        withAnimation(.spring(duration: 0.31, bounce: 0.045, blendDuration: 0.1)) {
            glass = next
        } completion: {
            guard glass == next else { return }
            envelope = next
        }
    }

    @ViewBuilder private var content: some View {
        if display.detached, display.busy || display.listening || display.phase == .success {
            HStack(spacing: 10) {
                if let icon = display.icon {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16).accessibilityHidden(true)
                }
                Text(display.app.isEmpty ? "Morse" : display.app)
                    .font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 135, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                if display.listening {
                    ControlWave(display: display, palette: palette)
                        .foregroundStyle(palette.record).scaleEffect(0.72).frame(width: 80)
                    control("stop.fill", "Finish speaking", .finish, record: true)
                } else if display.phase == .success {
                    control("plus", "New command", .edit)
                }
                control(
                    display.busy ? "stop.fill" : "xmark", display.busy ? "Stop (Esc)" : "Close Control (Esc)", .close)
            }
            .foregroundStyle(palette.ink)
            .padding(.leading, 14).padding(.trailing, 6).frame(height: 42)
            .onExitCommand { display.send(.close) }
        } else {
            ControlBar(display: display, drawsSurface: false)
        }
    }

    private func control(_ icon: String, _ label: String, _ action: ControlDisplay.Action, record: Bool = false)
        -> some View
    {
        Button {
            display.send(action)
        } label: {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 30)
                .foregroundStyle(record || display.busy ? palette.surface : palette.ink)
                .background(
                    record ? palette.record : display.busy ? palette.ink : palette.ink.opacity(0.07), in: Circle()
                )
                .contentShape(Circle())
        }
        .buttonStyle(ControlPress(secondary: !record && !display.busy, light: record ? palette.record : palette.focus))
        .accessibilityLabel(label).help(label)
    }
}
