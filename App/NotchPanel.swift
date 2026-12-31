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
    /// The window has room for the glass and its light.
    private var spread = false
    private var gathering: Task<Void, Never>?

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
        let moved = self.housing != housing
        self.housing = housing
        fit(housing)
        guard moved else { return }
        hang(housing)
        let view = NotchView(model: model, housing: housing)
        // The same view carries on when its screen changes, so nothing in it starts over.
        if let host { return host.rootView = view }
        let host = PillHost(rootView: view)
        self.host = host
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.onPointer = onPointer
        // As big as the window gets, hung from its top: spreading uncovers more of it and lays nothing
        // out again, so what's opening doesn't jump.
        let stage = NSView(frame: CGRect(origin: .zero, size: window.frame.size))
        // `hang` places it: AppKit's own margins misplace a view larger than its parent.
        stage.autoresizesSubviews = false
        stage.addSubview(host)
        window.contentView = stage
        hang(housing)
    }

    /// Spreads the window before the glass opens in it, and gathers it once the glass is gone.
    private func fit(_ housing: PillHousing) {
        if NotchForm(face(on: housing), housing).floor < 1 {
            gathering?.cancel()
            gathering = nil
            spread = true
        } else if spread, gathering == nil {
            gathering = Task { [weak self] in
                // Past the closing spring and the light's fade.
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, let housing = self.housing else { return }
                gathering = nil
                spread = false
                fit(housing)
            }
        }
        let frame = housing.window(spread: spread, room: NotchForm.room)
        guard window.frame != frame else { return }
        window.setFrame(frame, display: false)
        hang(housing)
    }

    private func hang(_ housing: PillHousing) {
        guard let host, let stage = host.superview else { return }
        let full = housing.window(spread: true, room: NotchForm.room).size
        host.frame = CGRect(
            x: (stage.bounds.width - full.width) / 2, y: stage.bounds.height - full.height, width: full.width,
            height: full.height)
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
        NotchFace(model.stage, camera: housing.camera)
    }

    /// The whole shape takes clicks where it has something to click. At rest that's where the
    /// pointer opens it: the camera, his strip, or the very edge of a screen without a camera.
    var clickArea: CGRect? {
        guard let housing else { return nil }
        let face = face(on: housing)
        if face.opens {
            return housing.restingArea
        }
        guard face != .pasted, model.stage.pill.takesClicks else { return nil }
        let agents = model.agents.count + (model.moreAgents > 0 ? 1 : 0)
        let form = NotchForm(face, housing, agents: agents)
        let bottom = housing.rect.maxY - form.height
        return CGRect(
            x: housing.rect.midX - form.width / 2, y: bottom, width: form.width, height: form.height + 1)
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
