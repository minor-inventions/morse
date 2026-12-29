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
    private var host: PillHost<NotchView>?
    private var closing: Task<Void, Never>?
    private var isShown = false
    private var near = false

    init(model: PillPanel.Model, onPointer: @escaping () -> Void) {
        self.model = model
        self.onPointer = onPointer
        // Above the menu bar's own items.
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    }

    /// Notes where the pointer is. Returns whether it just came near the camera or left it.
    func approach(_ pointer: CGPoint) -> Bool {
        // Only while he's out does he stay for a pointer a little further away.
        let now = housing?.isNear(pointer, already: near && isShown) ?? false
        defer { near = now }
        return now != near
    }

    /// At rest Morse stays out of sight until the pointer is near or an agent waits.
    func follow(_ housing: PillHousing) {
        let options = NSApp.currentSystemPresentationOptions
        place(
            housing.presented(
                fullScreen: options.contains(.fullScreen) || options.contains(.hideMenuBar),
                out: near || model.waiting || model.stage.meet != nil))
    }

    /// At rest there's something to show only while he's out.
    func place(_ housing: PillHousing) {
        let idle = face(on: housing) == .resting, rests = idle && !housing.out
        if rests { hide() } else { closing?.cancel() }
        if !rests, !window.isVisible {
            // Tucked away on the right screen, then shown, before he comes out: what changes in a hidden
            // window is just there, not sliding.
            prepare(idle ? housing.presented(fullScreen: false, out: false) : housing)
            window.orderFrontRegardless()
        }
        prepare(housing)
        if !rests { isShown = true }
    }

    /// Lets it shrink back into the camera, then takes the window away.
    func hide(now: Bool = false) {
        guard isShown || now else { return }
        isShown = false
        near = false
        window.ignoresMouseEvents = true
        closing?.cancel()
        if now { return window.orderOut(nil) }
        closing = Task { [window] in
            try? await Task.sleep(for: .milliseconds(420))
            // It may have opened again just as the wait ended.
            if !Task.isCancelled { window.orderOut(nil) }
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
        let view = NotchView(model: model, housing: housing)
        // The same view carries on when its screen changes, so an open chat keeps its focus.
        if let host { return host.rootView = view }
        let host = PillHost(rootView: view)
        self.host = host
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.onPointer = onPointer
        window.contentView = host
    }

    var showsIdle: Bool { isShown && housing?.out == true && face == .resting }

    /// Resolve the face once per move for both the click target and the eyes.
    /// `clicks`: a click there is Morse's even before it opens.
    var openingTarget: (area: CGRect, head: CGPoint?, clicks: Bool)? {
        guard let housing else { return nil }
        let face = face(on: housing)
        guard face.opens else { return nil }
        let idle = isShown && housing.out && face == .resting
        let head = idle ? housing.idleHead : nil
        return (housing.restingArea, head, head != nil || model.stage.meet != nil && housing.out)
    }

    var face: NotchFace? { housing.map(face(on:)) }

    private func face(on housing: PillHousing) -> NotchFace {
        NotchFace(model.stage, chat: model.showsChat, camera: housing.camera)
    }

    /// The whole shape takes clicks where it has something to click. At rest that's where the
    /// pointer opens it: the camera, his strip, or the very edge of a screen without a camera.
    var clickArea: CGRect? {
        guard let housing else { return nil }
        let face = face(on: housing)
        if face.opens {
            return housing.restingArea
        }
        guard face != .pasted, model.stage.pill.takesClicks(canReply: model.replyTo != nil) else { return nil }
        let agents = model.agents.count + (model.moreAgents > 0 ? 1 : 0)
        let form = NotchForm(face, housing, card: model.cardHeight, agents: agents)
        let bottom = housing.rect.maxY - form.height
        if model.showsChat, !model.composing, case .assistant = model.stage.pill {
            // Only the conversation's last row, so a run's own clicks can land under the rest.
            return CGRect(
                x: housing.rect.midX - model.drawn.width / 2, y: bottom + form.apron, width: model.drawn.width,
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
        #if DEBUG
            // `just run MORSE_FAKE_NOTCH=1`: a camera's notch on a screen without one, to see the
            // notch's faces on any Mac. It covers the middle of the menu bar.
            if notch == nil, ProcessInfo.processInfo.environment["MORSE_FAKE_NOTCH"] == "1" {
                let height = screen.frame.maxY - screen.visibleFrame.maxY
                notch = CGRect(x: screen.frame.midX - 92, y: screen.frame.maxY - height, width: 184, height: height)
            }
        #endif
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        self.init(
            id: number?.uint32Value ?? 0, frame: screen.frame, notch: notch,
            menuBar: screen.frame.maxY - screen.visibleFrame.maxY)
    }
}
