import AppKit
import SwiftUI

@MainActor
protocol ControlPresenting: AnyObject {
    func show()
    func update(target: CGRect?)
    func hide()
}

/// A nonactivating panel can accept a typed command without making Morse
/// the front application. The outline is another window that can't accept input.
@MainActor
final class ControlPanel: ControlPresenting {
    private let window = CommandWindow(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
    private let outline = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
    private let host: ControlHost<ControlDock>
    private let companion: ControlCompanionPanel
    private let display: ControlDisplay
    private var screen: NSScreen?
    private var layout: Task<Void, Never>?
    private var dismissal: Task<Void, Never>?
    private var avoiding: CGRect?
    private var badges: [NSPanel] = []
    private var observers: [NSObjectProtocol] = []
    var onScreenChange: () -> Void = {}

    init(_ display: ControlDisplay) {
        self.display = display
        host = ControlHost(rootView: ControlDock(display: display))
        companion = ControlCompanionPanel(display)
        host.rootView = ControlDock(display: display) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, window.isVisible, screen != nil else { return }
                fit()
            }
        }
        for panel in [window, outline] {
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.animationBehavior = .none
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.sharingType = .none
        }
        window.title = "Morse Control"
        window.hasShadow = true
        window.contentView = host
        window.displayModel = display
        outline.ignoresMouseEvents = true
        outline.hasShadow = false
        outline.contentView = NSHostingView(rootView: ControlOutline())
        let change: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { if self?.window.isVisible == true { self?.onScreenChange() } }
        }
        observers = [
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: change),
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: change),
        ]
    }

    func show() {
        display.detached = !NSWorkspace.shared.isVoiceOverEnabled
        screen = NSScreen.main
        update()
        window.makeKeyAndOrderFront(nil)
        if display.detached { companion.show(avoiding: window.frame) }
        display.focus += 1
    }

    func hide() {
        companion.hide()
        layout?.cancel()
        dismissal?.cancel()
        window.orderOut(nil)
        outline.orderOut(nil)
        for badge in badges { badge.orderOut(nil) }
        avoiding = nil
        screen = nil
    }

    /// Accessibility and AppKit use opposite vertical axes. On a second
    /// screen the zero still belongs to the primary display.
    static func appKitRect(_ frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    func update(target: CGRect? = nil) {
        dismissal?.cancel()
        avoiding = nil
        updateBadges()
        if let target, !target.isEmpty, let main = NSScreen.screens.first {
            let rect = Self.appKitRect(target, primaryHeight: main.frame.maxY)
            if let owner = NSScreen.screens.max(by: { $0.area(of: rect) < $1.area(of: rect) }),
                owner.area(of: rect) > 0
            {
                screen = owner
                let focus = rect.insetBy(dx: -9, dy: -8).intersection(owner.frame)
                avoiding = focus
                if outline.frame != focus { outline.setFrame(focus, display: true) }
                if !outline.isVisible { outline.orderFrontRegardless() }
            }
        }
        if avoiding == nil && outline.isVisible { outline.orderOut(nil) }
        place()
        switch display.phase {
        case .success, .notice, .point:
            // Give keys back to the editor immediately, retaining a clickable
            // result. Order out and back within one window-server transaction.
            if window.isKeyWindow && !NSWorkspace.shared.isVoiceOverEnabled {
                window.orderOut(nil)
                window.orderFrontRegardless()
            }
            if display.phase == .success { dismissWhenIdle() }
        case .review, .choosing:
            if window.isVisible && !window.isKeyWindow { window.makeKey() }
        default: break
        }
        // SwiftUI sometimes publishes fittingSize on the next MainActor turn.
        layout?.cancel()
        layout = Task { [weak self] in
            await Task.yield()
            guard let self, !Task.isCancelled else { return }
            place()
            if display.phase == .entry {
                window.makeKeyAndOrderFront(nil)
                display.focus += 1
            }
        }
    }

    private func dismissWhenIdle() {
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2800))
            guard let self, !Task.isCancelled, window.isVisible, display.phase == .success,
                !NSWorkspace.shared.isVoiceOverEnabled
            else { return }
            while window.frame.contains(NSEvent.mouseLocation) {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
            }
            display.send(.close)
        }
    }

    private func updateBadges() {
        let visible: Bool
        switch display.phase {
        case .choosing, .listening: visible = true
        default: visible = false
        }
        let items = visible ? display.options : []
        for badge in badges.dropFirst(items.count) { badge.orderOut(nil) }
        guard let main = NSScreen.screens.first else { return }
        var placed: [CGRect] = []
        for (index, item) in items.enumerated() {
            let rect = Self.appKitRect(item.frame, primaryHeight: main.frame.maxY)
            if badges.count == index {
                let panel = NSPanel(
                    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered, defer: false)
                panel.level = .statusBar
                panel.collectionBehavior = window.collectionBehavior
                panel.hidesOnDeactivate = false
                panel.ignoresMouseEvents = true
                panel.backgroundColor = .clear
                panel.isOpaque = false
                panel.hasShadow = true
                panel.animationBehavior = .none
                panel.contentView = NSHostingView(rootView: ControlNumber(value: index + 1))
                badges.append(panel)
            }
            guard let owner = NSScreen.screens.max(by: { $0.area(of: rect) < $1.area(of: rect) }),
                owner.area(of: rect) > 0
            else {
                badges[index].orderOut(nil)
                continue
            }
            screen = owner
            let anchor = rect.intersection(owner.visibleFrame)
            guard !anchor.isEmpty else {
                badges[index].orderOut(nil)
                continue
            }
            let frame = Self.badgeFrame(near: anchor, visible: owner.visibleFrame, avoiding: placed)
            placed.append(frame)
            badges[index].setFrame(frame, display: true)
            badges[index].orderFrontRegardless()
        }
    }

    static func badgeFrame(near box: CGRect, visible: CGRect, avoiding: [CGRect]) -> CGRect {
        let candidates = [
            CGPoint(x: box.minX - 30, y: box.midY - 13), CGPoint(x: box.maxX + 4, y: box.midY - 13),
            CGPoint(x: box.minX - 8, y: box.maxY + 2), CGPoint(x: box.minX - 8, y: box.minY - 28),
            CGPoint(x: box.minX - 8, y: box.maxY - 17),
        ].map {
            CGRect(
                x: min(visible.maxX - 26, max(visible.minX, $0.x.rounded())),
                y: min(visible.maxY - 26, max(visible.minY, $0.y.rounded())), width: 26, height: 26)
        }
        return candidates.first { rect in !avoiding.contains { $0.intersects(rect) } } ?? candidates[0]
    }

    private func place() {
        fit()
        companion.update(target: avoiding, avoiding: window.frame)
    }

    private func fit() {
        guard let visible = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let inset = 22 + max(0, (76 - size.height) / 2)
        var frame = NSRect(
            x: round(visible.midX - size.width / 2), y: round(visible.minY + inset),
            width: size.width, height: ceil(size.height))
        if (avoiding.map { $0.intersects(frame) && $0.height < visible.height * 0.75 } ?? false)
            || badges.contains(where: { $0.isVisible && $0.frame.intersects(frame) })
        {
            frame.origin.y = round(visible.maxY - size.height - inset)
        }
        if window.frame != frame { window.setFrame(frame, display: true) }
        window.invalidateShadow()
    }
}

private extension NSScreen {
    func area(of rect: CGRect) -> CGFloat {
        let overlap = frame.intersection(rect)
        return overlap.isNull ? 0 : overlap.width * overlap.height
    }
}

final class CommandWindow: NSPanel {
    weak var displayModel: ControlDisplay?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { displayModel?.send(.close) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 { displayModel?.send(.close); return true }
        if modifiers == .command, event.keyCode == 36, let displayModel,
            case .review(let id, _) = displayModel.phase
        {
            if !event.isARepeat {
                let read = displayModel.needsExpansion && !displayModel.expanded
                displayModel.send(read ? .expand : .approve(id))
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class ControlHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
