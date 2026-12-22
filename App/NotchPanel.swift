import AppKit
import MorseShell
import SwiftUI

/// Morse at the top of a screen: the notch grows into whatever it has to say. `PillPanel`
/// decides when it shows.
@MainActor
final class NotchPanel {
    let window = PlaceWindow(size: NotchForm.room)
    private let model: PillPanel.Model
    private let onPointer: () -> Void
    private var housing: PillHousing?
    private var closing: Task<Void, Never>?
    private var isShown = false

    init(model: PillPanel.Model, onPointer: @escaping () -> Void) {
        self.model = model
        self.onPointer = onPointer
        // Above the menu bar's own items.
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    }

    func show(_ housing: PillHousing) {
        closing?.cancel()
        prepare(housing)
        isShown = true
        if !window.isVisible { window.orderFrontRegardless() }
    }

    /// Nothing to say: only the camera's notch. The view waits there for the next take.
    func rest(_ housing: PillHousing) {
        hide()
        prepare(housing)
    }

    /// Lets it shrink back into the camera, then takes the window away.
    func hide(now: Bool = false) {
        guard isShown || now else { return }
        isShown = false
        window.ignoresMouseEvents = true
        closing?.cancel()
        if now { return window.orderOut(nil) }
        closing = Task { [window] in
            do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
            window.orderOut(nil)
        }
    }

    private func prepare(_ housing: PillHousing) {
        guard self.housing != housing else { return }
        self.housing = housing
        let width = max(NotchForm.room.width, housing.rect.width + 2 * NotchForm.side + 80)
        let height = housing.rect.height + NotchForm.room.height
        window.setFrame(
            CGRect(x: housing.rect.midX - width / 2, y: housing.rect.maxY - height, width: width, height: height),
            display: false)
        let host = PillHost(rootView: NotchView(model: model, housing: housing))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.onPointer = onPointer
        window.contentView = host
    }

    /// The whole shape takes clicks where it has something to click. At rest that's where the
    /// pointer opens it: the camera, or the very edge of a screen without one, so the menu bar
    /// there still works.
    var clickArea: CGRect? {
        guard let housing else { return nil }
        let face = NotchFace(model.stage, chat: model.showsChat)
        if face == .resting {
            return housing.camera
                ? housing.rect.insetBy(dx: 0, dy: -1)
                : CGRect(x: housing.rect.minX, y: housing.rect.maxY - 2, width: housing.rect.width, height: 4)
        }
        guard face != .pasted, model.stage.pill.takesClicks(canReply: model.replyTo != nil) else { return nil }
        let form = NotchForm(face, housing, card: model.cardHeight)
        let bottom = housing.rect.maxY - form.height
        if model.showsChat, !model.composing, case .assistant = model.stage.pill {
            // Only the conversation's last row, so a run's own clicks can land under the rest.
            return CGRect(
                x: housing.rect.midX - model.drawn.width / 2, y: bottom, width: model.drawn.width,
                height: model.drawn.height)
        }
        return CGRect(
            x: housing.rect.midX - form.width / 2, y: bottom, width: form.width, height: form.height + 1)
    }

    /// Where the conversation scrolls, on the screen.
    var transcript: CGRect? {
        guard let housing else { return nil }
        return CGRect(
            x: housing.rect.midX - ChatCardGlass.width / 2,
            y: housing.rect.minY - NotchForm.gap - model.transcriptHeight, width: ChatCardGlass.width,
            height: model.transcriptHeight)
    }
}

extension PillScreen {
    @MainActor init(_ screen: NSScreen) {
        let depth = screen.safeAreaInsets.top
        var notch: CGRect?
        if depth > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
            right.minX > left.maxX
        {
            notch = CGRect(
                x: left.maxX, y: screen.frame.maxY - depth, width: right.minX - left.maxX, height: depth)
        }
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        self.init(
            id: number?.uint32Value ?? 0, frame: screen.frame, notch: notch,
            menuBar: screen.frame.maxY - screen.visibleFrame.maxY)
    }
}
