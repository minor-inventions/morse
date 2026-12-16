import AppKit
import MorseCore
import MorseDo
import SwiftUI

/// Where a spoken task shows while it runs: a capsule at the bottom center, in place of the
/// dictation pill. It takes no clicks (they reach the app under it) and is left out of every
/// screen picture, the planner's included.
@MainActor
final class DoPanel {
    private let panel: NSPanel
    private let host: NSHostingView<DoPillView>
    /// The capsule's room: wide enough for a step and its caption.
    static let size = CGSize(width: 520, height: 64)

    init(session: AgentSession) {
        panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        // Out of every capture (the planner's picture of the screen too), but for snapshots.
        panel.sharingType = AppDefaults.snapshotting ? .readOnly : .none
        panel.title = "Morse"
        host = NSHostingView(rootView: DoPillView(session: session))
        panel.contentView = host
    }

    var isVisible: Bool { panel.isVisible }
    /// For snapshots.
    var window: NSWindow { panel }

    func show() {
        place()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    /// Bottom center of the screen in front, above the Dock, like the dictation pill.
    private func place() {
        guard let screen = NSScreen.main else { return }
        let frame = Pill.frame(size: Self.size, screen: screen.frame, visible: screen.visibleFrame)
        panel.setFrame(frame, display: true)
    }
}

/// The capsule: what Morse heard, is doing, is about to do, or did.
struct DoPillView: View {
    let session: AgentSession

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            HStack(spacing: Look.Space.x8) {
                mark
                VStack(alignment: .leading, spacing: Look.Space.x2) {
                    Text(title)
                        .font(Look.bodyMedium)
                        .foregroundStyle(Look.capsuleInk)
                        .lineLimit(1)
                    if let detail {
                        Text(detail)
                            .font(Look.callout)
                            .foregroundStyle(Look.capsuleInk.opacity(0.7))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, Look.Space.x16)
            .padding(.vertical, Look.Space.x8)
            .background(Capsule().fill(Look.capsule))
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
        .frame(width: DoPanel.size.width, height: DoPanel.size.height, alignment: .bottom)
    }

    @ViewBuilder private var mark: some View {
        switch session.phase {
        case .listening:
            Image(systemName: "waveform").foregroundStyle(Look.voiceGlow)
        case .thinking, .acting:
            Mark.working.view(height: Look.Space.x16).foregroundStyle(Look.capsuleInk)
        case .confirming(let countdown):
            Text("\(countdown.remaining)")
                .font(Look.bodyStrong, tabular: true)
                .foregroundStyle(Look.capsule)
                .frame(width: Look.Space.x20, height: Look.Space.x20)
                .background(Circle().fill(Look.warning))
        case .finished:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Look.success)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Look.danger)
        case .stopped:
            Image(systemName: "stop.circle.fill").foregroundStyle(Look.capsuleInk.opacity(0.7))
        case .idle:
            EmptyView()
        }
    }

    private var title: String {
        switch session.phase {
        case .idle: ""
        case .listening(let heard): heard.isEmpty ? "Listening…" : heard
        case .thinking(let task): task
        case .acting(let step): step
        case .confirming(let countdown): "About to press “\(countdown.target)”"
        case .finished(let summary): summary ?? "Done"
        case .failed(let why): why
        case .stopped(let why): why
        }
    }

    private var detail: String? {
        switch session.phase {
        case .listening: return "Let go to do it"
        case .thinking: return session.escapeArmed ? "Esc again to stop" : "Working on it · Esc twice to stop"
        case .acting: return session.escapeArmed ? "Esc again to stop" : session.said ?? "Esc twice to stop"
        case .confirming: return "Esc to stop"
        case .finished, .failed, .stopped, .idle: return nil
        }
    }
}
