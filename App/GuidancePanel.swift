import AppKit
import MorseAgent
import MorseOverlay
import SwiftUI

/// Native buttons only. The diagram and marks remain click-through, and no page
/// content gets to supply a button, its label or its target.
@MainActor
final class GuidancePanel {
    enum Action { case start, check, arm, cancel, resume, back, next, review, end }

    struct State {
        var guide: Walkthrough?
        var page: Int?
        var count = 0
        var review = false
        var message: String?
        var hasControls: Bool { guide != nil || count > 1 || review }
    }

    private var panel: NSPanel?
    var visible: Bool { panel?.isVisible == true }

    func show(_ state: State, over window: CGRect?, action: @escaping (Action) -> Void) {
        guard state.hasControls else { return hide() }
        let panel = panel ?? OverlayCanvas.makePanel(frame: .zero)
        self.panel = panel
        panel.ignoresMouseEvents = false
        panel.hasShadow = true
        let host = GuideHost(rootView: Controls(state: state, action: action))
        let size = host.fittingSize
        let area = OverlayCanvas.area(for: window)
        let frame = CGRect(x: area.midX - size.width / 2, y: area.minY + 68, width: size.width, height: size.height)
        panel.contentView = host
        panel.setFrame(frame.integral, display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    private final class GuideHost: NSHostingView<Controls> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    /// This panel never becomes key. AppKit's inactive prominent button can
    /// otherwise show white lettering on a nearly white background.
    private struct Primary: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Look.accent, in: Capsule())
                .brightness(configuration.isPressed ? -0.10 : 0)
        }
    }

    struct Controls: View {
        let state: State
        let action: (Action) -> Void

        var body: some View {
            HStack(spacing: 10) {
                if let guide = state.guide { walkthrough(guide) }
                if let index = state.page, state.count > 1 {
                    if state.guide != nil { separator }
                    Button {
                        action(.back)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(index == 0).accessibilityLabel("Previous diagram step")
                    Text("\(index + 1) of \(state.count)").monospacedDigit()
                    Button {
                        action(.next)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(index + 1 >= state.count).accessibilityLabel("Next diagram step")
                }
                if state.review {
                    Button("Review coding task…") { action(.review) }
                }
                separator
                Button {
                    action(.end)
                } label: {
                    Image(systemName: "xmark").frame(width: 22, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("End session")
                .help("End session (Esc)")
            }
            .font(.body.weight(.medium))
            .controlSize(.regular)
            .tint(Look.accent)
            .foregroundStyle(Look.ink)
            .padding(.leading, 14).padding(.trailing, 9).padding(.vertical, 9)
            .background(Look.paper, in: Capsule())
            .overlay { Capsule().strokeBorder(Look.rule) }
            .fixedSize()
        }

        var separator: some View { Divider().frame(height: 16) }

        @ViewBuilder
        func walkthrough(_ guide: Walkthrough) -> some View {
            switch guide.state {
            case .offered:
                Button("Start walkthrough") { action(.start) }
                    .buttonStyle(Primary())
                    .help("Keep this step on screen. Each check shares one fresh window with your assistant.")
            case .waiting:
                Text(state.message ?? "Step \(guide.step)").monospacedDigit()
                Button("Check step") { action(.check) }
                    .buttonStyle(Primary())
                    .help("Share the current window once to check what changed")
                Button("Check after click") { action(.arm) }
                    .help("Share this window once after your next click in it")
            case .armed:
                Label("Checking after your next click", systemImage: "cursorarrow.click")
                Button("Cancel") { action(.cancel) }
            case .paused:
                Text("Paused")
                Button("Continue here") { action(.resume) }
                    .help("Share this front window with your assistant and continue the walkthrough here")
            case .checking:
                Text("Checking step \(guide.step)…")
            case .finished:
                Label("Walkthrough complete", systemImage: "checkmark.circle")
            }
        }
    }
}
