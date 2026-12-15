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

    func show(_ state: State, over window: CGRect?, avoiding mark: CGRect?, action: @escaping (Action) -> Void) {
        guard state.hasControls else { return hide() }
        let panel = panel ?? OverlayCanvas.makePanel(frame: .zero)
        self.panel = panel
        panel.ignoresMouseEvents = false
        panel.hasShadow = true
        let controls = Controls(state: state, action: action)
        // Keep the material and its backing view alive across step changes.
        let host: GuideHost
        if let existing = panel.contentView as? GuideHost {
            existing.rootView = controls
            host = existing
        } else {
            host = GuideHost(rootView: controls)
            panel.contentView = host
        }
        let frame = OverlayCanvas.guideFrame(size: host.fittingSize, over: window, avoiding: mark)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    func makeRoom(for mark: CGRect) {
        guard let panel, panel.isVisible, let host = panel.contentView as? GuideHost else { return }
        let frame = OverlayCanvas.guideFrame(size: host.fittingSize, over: mark, avoiding: mark)
        if frame != panel.frame { panel.setFrame(frame, display: true) }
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
        @Environment(\.assistantAction) private var action
        @Environment(\.assistantActionLabel) private var label

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(label)
                .font(Look.bodyStrong)
                .padding(.horizontal, 14).frame(height: 30)
                .background(action, in: Capsule())
                .contentShape(Capsule())
                .brightness(configuration.isPressed ? -0.10 : 0)
        }
    }

    /// The step label stays passive. Give the secondary action a visible edge
    /// and keep all its padding inside the button's hit area.
    private struct Secondary: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(.horizontal, 11).frame(height: 30)
                .background(.primary.opacity(configuration.isPressed ? 0.16 : 0.07), in: Capsule())
                .contentShape(Capsule())
        }
    }

    struct Controls: View {
        let state: State
        let action: (Action) -> Void
        @Environment(\.colorScheme) private var scheme

        /// The window below the guide can be white in Dark Mode or black in Light Mode.
        private var tint: Color { scheme == .dark ? .black.opacity(0.5) : .white.opacity(0.22) }

        var body: some View {
            AssistantGlassGroup {
                HStack(spacing: 8) {
                    if let guide = state.guide {
                        HStack(spacing: 7) { walkthrough(guide) }
                            .padding(.leading, guide.state == .offered ? 5 : 14)
                            .padding(.trailing, guide.checking || guide.finished ? 14 : 5)
                            .frame(height: 40)
                            .assistantGlass(in: Capsule(), tint: tint)
                    }
                    if let index = state.page, state.count > 1 {
                        HStack(spacing: 0) {
                            arrow("chevron.left", .back)
                                .disabled(index == 0).accessibilityLabel("Previous diagram step")
                            Text("\(index + 1) of \(state.count)").font(Look.bodyMedium, tabular: true)
                            arrow("chevron.right", .next)
                                .disabled(index + 1 >= state.count).accessibilityLabel("Next diagram step")
                        }
                        .assistantGlass(in: Capsule(), tint: tint)
                    }
                    if state.review {
                        Button {
                            action(.review)
                        } label: {
                            Label("Review coding task…", systemImage: "chevron.left.forwardslash.chevron.right")
                                .padding(.horizontal, 15).frame(height: 40)
                                .contentShape(Capsule())
                                .assistantGlass(in: Capsule(), tint: tint, interactive: true)
                        }
                    }
                    Button {
                        action(.end)
                    } label: {
                        Image(systemName: "xmark")
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                            .assistantGlass(in: Circle(), tint: tint, interactive: true)
                    }
                    .accessibilityLabel("End session")
                    .help("End session (Esc)")
                }
            }
            .buttonStyle(.plain)
            .font(Look.bodyMedium)
            .controlSize(.regular)
            .foregroundStyle(.primary)
            // Keep the controls active while the guided app has keyboard focus.
            .environment(\.appearsActive, true)
            .fixedSize()
        }

        private func arrow(_ symbol: String, _ direction: Action) -> some View {
            Button {
                action(direction)
            } label: {
                Image(systemName: symbol).frame(width: 36, height: 40).contentShape(Rectangle())
            }
        }

        @ViewBuilder
        func walkthrough(_ guide: Walkthrough) -> some View {
            switch guide.state {
            case .offered:
                Button("Start walkthrough") { action(.start) }
                    .buttonStyle(Primary())
                    .help("Keep this step on screen. Each check shares one fresh window with your assistant.")
            case .waiting:
                Text(state.message ?? "Step \(guide.step)").font(Look.bodyMedium, tabular: true).padding(.trailing, 5)
                Button("Check step") { action(.check) }
                    .buttonStyle(Primary())
                    .help("Share the current window once to check what changed")
                Button("Check after click") { action(.arm) }
                    .buttonStyle(Secondary())
                    .help("Share this window once after your next click in it")
            case .armed:
                Label("Checking after your next click", systemImage: "cursorarrow.click")
                Button("Cancel") { action(.cancel) }.buttonStyle(Secondary())
            case .paused:
                Text("Paused")
                Button("Continue here") { action(.resume) }
                    .buttonStyle(Primary())
                    .help("Share this front window with your assistant and continue the walkthrough here")
            case .checking:
                Text("Checking step \(guide.step)…").font(Look.bodyMedium, tabular: true)
            case .finished:
                Label("Walkthrough complete", systemImage: "checkmark.circle")
            }
        }
    }
}
