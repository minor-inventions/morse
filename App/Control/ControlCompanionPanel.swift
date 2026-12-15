import AppKit
import SwiftUI

/// A companion belongs to one visible Control session. It neither moves nor
/// traps the real pointer. Only the ordinary Control window takes input.
@MainActor final class ControlCompanionPanel {
    private let panel = NSPanel(
        contentRect: .init(origin: .zero, size: ControlCompanion.size), styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
    private let display: ControlDisplay
    private let motion = CompanionMotion()
    private var local: Any?
    private var global: Any?
    private var travel: Task<Void, Never>?
    private var destination: CGPoint?
    private var attached = false
    private var target: CGRect?
    private var dock: CGRect = .zero
    private var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(_ display: ControlDisplay) {
        self.display = display
        panel.title = "Morse"
        panel.ignoresMouseEvents = true
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.hasShadow = false
        panel.sharingType = .none
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: ControlCompanion(display: display, motion: motion))
    }

    func show(avoiding dock: CGRect) {
        guard !attached else { return }
        attached = true
        self.dock = dock
        target = nil
        destination = nil
        motion.appear(reduced: reduced)
        position(immediate: true)
        panel.orderFrontRegardless()
        motion.activity(idle: true, reduced: reduced)
        global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.follow() }
            return event
        }
    }

    func hide() {
        guard attached else { return }
        attached = false
        if let global { NSEvent.removeMonitor(global) }
        if let local { NSEvent.removeMonitor(local) }
        local = nil
        global = nil
        travel?.cancel()
        travel = nil
        destination = nil
        target = nil
        motion.leave(reduced: reduced, from: display.phase) { [weak self] in
            guard let self, !attached else { return }
            panel.orderOut(nil)
        }
    }

    private func follow() {
        guard attached, target == nil,
            display.phase == .entry || display.listening || display.busy
        else { return }
        motion.activity(idle: display.phase == .entry, reduced: reduced)
        if !reduced { position() }
    }

    func update(target rect: CGRect?, avoiding dock: CGRect) {
        guard attached else { return }
        self.dock = dock
        switch display.phase {
        case .success, .notice, .checking: break
        default: target = rect
        }
        motion.activity(idle: display.phase == .entry, reduced: reduced)
        position()
    }

    /// Each candidate keeps the face out of the field itself. The caption
    /// and command panel take priority over the preferred side at an edge.
    static func position(near item: CGRect, on bounds: CGRect, dock: CGRect, caption: String?) -> CGRect {
        let size = ControlCompanion.size
        let width = occupiedWidth(caption)
        let height: CGFloat = caption != nil ? size.height : 52
        let visible = bounds.insetBy(dx: 6, dy: 6)
        var candidates = [
            CGPoint(x: item.maxX + width / 2 + 10, y: item.midY + (caption != nil ? 7 : 23)),
            CGPoint(x: item.minX - width / 2 - 10, y: item.midY + (caption != nil ? 7 : 23)),
            CGPoint(x: item.midX, y: item.maxY + height - 14),
            CGPoint(x: item.midX, y: item.minY - 40),
        ]
        if !dock.isEmpty, dock.intersects(bounds) {
            candidates.append(CGPoint(x: item.midX, y: dock.maxY + height - 17))
            candidates.append(CGPoint(x: item.midX, y: dock.minY - 37))
        }
        let choices = candidates.map { point -> CGRect in
            let left = min(visible.maxX - width, max(visible.minX, point.x - width / 2))
            let top = min(visible.maxY, max(visible.minY + height, point.y + 27))
            return CGRect(x: left.rounded(), y: (top - height).rounded(), width: width, height: height)
        }
        let occupied = item.insetBy(dx: -4, dy: -4)
        let best =
            choices.first { !$0.intersects(occupied) && !$0.intersects(dock) }
            ?? choices.first { !$0.intersects(occupied) } ?? choices[0]
        return CGRect(
            x: (best.midX - size.width / 2).rounded(), y: best.maxY - size.height,
            width: size.width, height: size.height)
    }

    static func occupiedWidth(_ caption: String?) -> CGFloat {
        guard let caption else { return 60 }
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let label = (caption as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        return min(ControlCompanion.size.width, max(64, label + 40))
    }

    private func position(immediate: Bool = false) {
        let anchor = target ?? CGRect(origin: NSEvent.mouseLocation, size: CGSize(width: 1, height: 1))
        guard
            let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) })
                ?? NSScreen.main
        else { return }
        let frame = Self.position(
            near: anchor, on: screen.visibleFrame, dock: dock, caption: ControlCompanion.caption(display))
        motion.lookLeft = frame.midX >= anchor.midX
        guard frame.origin != destination else { return }
        destination = frame.origin
        if immediate || reduced || panel.screen != screen {
            travel?.cancel()
            travel = nil
            panel.setFrame(frame, display: true)
            return
        }
        guard travel == nil else { return }
        travel = Task { [weak self] in
            var last = ContinuousClock.now
            // NSWindow rounds its origin to the pixel grid. Integrate the
            // unrounded position so a final fraction never spins at rest.
            var start = self?.panel.frame.origin ?? frame.origin
            while !Task.isCancelled, let self, attached, let destination {
                let dx = destination.x - start.x
                let dy = destination.y - start.y
                if hypot(dx, dy) < 1.5 || reduced {
                    panel.setFrameOrigin(destination)
                    travel = nil
                    return
                }
                let seconds = min(0.048, max(0.008, Double(last.duration(to: .now).components.attoseconds) / 1e18))
                last = .now
                let amount = 1 - exp(-seconds / (target == nil ? 0.061 : 0.042))
                start = CGPoint(x: start.x + dx * amount, y: start.y + dy * amount)
                panel.setFrameOrigin(start)
                try? await Task.sleep(for: .milliseconds(12))
            }
        }
    }
}
