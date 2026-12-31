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
    private var room = NotchRoom()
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
            prepare(idle ? housing.presented(fullScreen: false, out: false) : housing, showing: true)
            window.orderFrontRegardless()
        }
        prepare(housing, showing: !rests)
        if !rests { isShown = true }
    }

    /// Lets it shrink back into the camera, then takes the window away.
    func hide(now: Bool = false) {
        guard isShown || now else { return }
        isShown = false
        near = false
        window.ignoresMouseEvents = true
        closing?.cancel()
        if now { return away() }
        closing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(420))
            // It may have opened again just as the wait ended.
            if !Task.isCancelled { self?.away() }
        }
    }

    private func away() {
        window.orderOut(nil)
        if let housing { fit(housing, showing: false) }
    }

    private func prepare(_ housing: PillHousing, showing: Bool) {
        let moved = self.housing != housing
        self.housing = housing
        fit(housing, showing: showing)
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

    /// Spreads the window before the glass opens in it, and gathers it once what's shrinking is done.
    private func fit(_ housing: PillHousing, showing: Bool) {
        let due = room.gathersAt
        room.fit(
            housing, glass: form(on: housing).floor < 1, visible: window.isVisible, showing: showing,
            at: CACurrentMediaTime(),
            // Past the closing spring and the light's fade.
            settle: PillPanel.slowdown)
        if room.gathersAt != due {
            gathering?.cancel()
            gathering = room.gathersAt.map { _ in
                Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(PillPanel.slowdown)) } catch { return }
                    guard let self, let housing = self.housing else { return }
                    room.gather()
                    fit(housing, showing: isShown)
                }
            }
        }
        let frame = housing.window(spread: room.spread, room: NotchForm.room)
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
        return area(of: form(on: housing), on: housing)
    }

    private func form(on housing: PillHousing) -> NotchForm {
        NotchForm(face(on: housing), housing, agents: model.agents.count + (model.moreAgents > 0 ? 1 : 0))
    }

    private func area(of form: NotchForm, on housing: PillHousing) -> CGRect {
        CGRect(
            x: housing.rect.midX - form.width / 2, y: housing.rect.maxY - form.height, width: form.width,
            height: form.height + 1)
    }

    /// Where the pointer matters: what brings him out, and whatever he shows.
    var reach: CGRect? {
        housing.map { $0.reach.union(area(of: form(on: $0), on: $0)) }
    }

    #if DEBUG
        /// The window holds all of what's shown, so a picture of it isn't cropped.
        var holdsForm: Bool {
            guard let housing else { return false }
            let form = area(of: form(on: housing), on: housing)
            return window.frame.insetBy(dx: 0, dy: -1).contains(form)
        }
    #endif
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
