import AppKit
import MorseCore
import SwiftUI

/// The state a paper sheet's view draws, changed by the keyboard and the pointer.
@MainActor @Observable final class PaperSheetModel {
    var list: PickList
    /// Set when the highlight moved by keyboard, so VoiceOver and the scroll follow it.
    var keyboardMoved = 0

    init(_ list: PickList) { self.list = list }
}

/// Where a picker's sheet hangs from: the view whose edge it lines up with.
@MainActor final class PaperAnchor {
    weak var view: NSView?

    var screenRect: NSRect? {
        guard let view, let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }
}

/// Puts a `PaperAnchor` on the view it's the background of.
struct PaperAnchorReader: NSViewRepresentable {
    let anchor: PaperAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}

/// A Morse-drawn menu for choosing a value: a borderless child window under (or over) its
/// trigger, closed by a pick, Esc, a click anywhere else or switching apps. Action and context
/// menus stay the system's own (docs/design/system.md, Pickers).
@MainActor final class PaperSheet {
    /// One sheet at a time, as with menus.
    private(set) static weak var shown: PaperSheet?

    let model: PaperSheetModel
    private let panel: Panel
    private weak var parent: NSWindow?
    private let anchor: NSRect
    private let edge: HorizontalEdge
    private let picked: (PickList.Pick) -> Void
    private let closed: () -> Void
    private var above: Bool?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var typed = ""
    private var typedAt = Date.distantPast

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }

    /// Nil when the anchor isn't in a window.
    init?(
        list: PickList, anchor: PaperAnchor, edge: HorizontalEdge, title: String, faces: @escaping PaperFaces,
        search: PaperSearch, picked: @escaping (PickList.Pick) -> Void, closed: @escaping () -> Void
    ) {
        guard let rect = anchor.screenRect, let parent = anchor.view?.window else { return nil }
        model = PaperSheetModel(list)
        self.parent = parent
        self.anchor = rect
        self.edge = edge
        self.picked = picked
        self.closed = closed
        panel = Panel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.setAccessibilityLabel(title)
        let width = min(max(rect.width, PaperSheetView.minWidth), PaperSheetView.maxWidth)
        let view = PaperSheetView(model: model, title: title, faces: faces, search: search, width: width) {
            [weak self] in
            self?.choose($0)
        } resized: { [weak self] size in
            self?.place(size)
        }
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        panel.contentView = host
        place(host.fittingSize)
    }

    func show() {
        Self.shown?.close()
        Self.shown = self
        parent?.addChildWindow(panel, ordered: .above)
        // Only a sheet with a search field takes the keyboard; the rest leave the window key.
        if model.list.showsSearch { panel.makeKeyAndOrderFront(nil) } else { panel.orderFront(nil) }
        watch()
    }

    func close() {
        guard Self.shown === self else { return }
        Self.shown = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        parent?.makeKey()
        closed()
    }

    private func choose(_ pick: PickList.Pick) {
        close()
        picked(pick)
    }

    /// Sizes the window to the sheet plus its shadow's room. Which side of the trigger it opens
    /// on is fixed when it first opens, so narrowing a search never makes it jump.
    private func place(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let room = Look.Float.room
        let screen = (parent?.screen ?? NSScreen.main)?.visibleFrame ?? .infinite
        let gap = Look.Space.x4
        let sheet = CGSize(width: size.width - 2 * room, height: size.height - 2 * room)
        if above == nil {
            above = anchor.minY - gap - sheet.height < screen.minY && anchor.maxY + gap + sheet.height <= screen.maxY
        }
        var x = edge == .leading ? anchor.minX : anchor.maxX - sheet.width
        x = min(max(x, screen.minX), screen.maxX - sheet.width)
        let y = above == true ? anchor.maxY + gap : anchor.minY - gap - sheet.height
        panel.setFrame(NSRect(x: x - room, y: y - room, width: size.width, height: size.height), display: true)
    }

    private func watch() {
        monitors.append(
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return key(event) ? nil : event
            } as Any)
        monitors.append(
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
                [weak self] event in
                guard let self, event.window !== panel else { return event }
                // A click on the trigger only closes: its button would open the sheet again.
                let onTrigger = event.window === parent && anchor.contains(NSEvent.mouseLocation)
                close()
                return onTrigger ? nil : event
            } as Any)
        monitors.append(
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in self?.close() }
            } as Any)
        let center = NotificationCenter.default
        for (name, object) in [
            (NSApplication.didResignActiveNotification, nil), (NSWindow.willCloseNotification, parent),
            (NSWindow.didMoveNotification, parent), (NSWindow.didResizeNotification, parent),
            (NSWindow.didMiniaturizeNotification, parent),
        ] as [(Notification.Name, AnyObject?)] {
            observers.append(
                center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.close() }
                })
        }
    }

    /// Arrows, Return, Esc and, without a search field, type to select. Whether it was used up.
    private func key(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case 126, 125:  // up, down
            model.list.move(by: event.keyCode == 126 ? -1 : 1)
            model.keyboardMoved += 1
        case 36, 76:  // Return, Enter
            if let pick = model.list.picked { choose(pick) }
        case 53:  // Esc: clear the search first, then close
            if model.list.query.isEmpty { close() } else { model.list.query = "" }
        case 48:  // Tab has nowhere to go
            break
        default:
            guard !model.list.showsSearch, let characters = event.charactersIgnoringModifiers,
                characters.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " })
            else { return model.list.showsSearch ? false : true }
            typed = Date.now.timeIntervalSince(typedAt) < 1 ? typed + characters : characters
            typedAt = .now
            model.list.jump(to: typed)
            model.keyboardMoved += 1
        }
        return true
    }
}
