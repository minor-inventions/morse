import AppKit
import MorseContext

/// Keeps native handles in the driver. Neither the app's UI nor a provider
/// receives an executable reference to another application's controls.
@MainActor
public final class MacControlDesktop: ControlDesktop {
    public var pictures = false {
        didSet {
            if oldValue != pictures {
                stopDriver()
                image = nil
            }
        }
    }
    public var allowsPicture: Bool { pictures && ScreenPicture.isAllowed }
    private var live: CuaConnection?
    private var closing: Task<Void, Never>?
    private var image: CuaImage?
    public var available: Bool { cua.present }
    private let installed: () -> [String: URL]
    private let focus: Focus
    private let cua: CuaDriver
    public var frontmost: FrontApp? { focus.current() }

    /// Exempt just the active helper's events. A real keystroke or click
    /// still cancels a command while the driver is delivering input.
    public func issuedByHelper(_ event: CGEvent) -> Bool {
        live?.owns(event.getIntegerValueField(.eventSourceUnixProcessID)) == true
    }

    /// The two reads must name the same process throughout a review. Tests
    /// supply a private fixture window in place of the user's real desktop.
    struct Focus: Sendable {
        let current: @MainActor @Sendable () -> FrontApp?
        let window: @Sendable (pid_t) -> AXUIElement?
        let allowed: @MainActor @Sendable (FrontApp) -> Bool
    }
    private var binding: Binding?
    private var observation: ControlNodes?
    private var reviewed: ControlNodes?
    private var focusedElement: AXUIElement?
    private var apps: [String: URL] = [:]
    private var reviewedApps: [String: URL] = [:]
    private var revision = UUID()

    public convenience init(installed: @escaping () -> [String: URL]) {
        self.init(
            installed: installed,
            focus: Focus(
                current: FrontApp.current, window: ScreenReader.focusedWindow,
                allowed: Self.allowed), cua: CuaDriver.bundled)
    }

    init(installed: @escaping () -> [String: URL], focus: Focus, cua: CuaDriver) {
        self.installed = installed
        self.focus = focus
        self.cua = cua
    }

    /// Only application termination waits for the helper and its private folder.
    @discardableResult public func stopDriver() -> Task<Void, Never>? {
        if let live {
            closing = live.stop(after: closing)
            self.live = nil
        }
        return closing
    }

    public func clear() {
        stopDriver()
        image = nil
        binding = nil
        observation = nil
        reviewed = nil
        focusedElement = nil
        apps = [:]
        reviewedApps = [:]
        revision = UUID()
    }

    private func connection() -> CuaConnection {
        if let live { return live }
        let channel = CuaConnection(driver: cua, pictures: allowsPicture)
        live = channel
        return channel
    }

    private func address(for current: Binding, stamp: UUID, step: ControlStep? = nil) throws -> CuaWindow {
        guard let frame = current.frame else { throw ControlIssue.changed }
        let numbered =
            step?.target.map { target in
                (observation?.targets.filter { $0.matches(target.name) }.count ?? 0) > 1
            } ?? false
        return CuaWindow(pid: current.pid, title: current.title ?? "", frame: frame, numbered: numbered) {
            [weak self] in
            guard let self, self.revision == stamp, self.binding?.valid == true else { return false }
            // stillMatches below checks the selection. Also require the very
            // same element to hold application focus immediately before typing.
            if case .type(let field, _) = step {
                guard let element = self.observation?.element(for: field),
                    ControlNodes.isFocused(element, pid: current.pid)
                else { return false }
            }
            return [step?.target, step?.destination].compactMap { $0 }.allSatisfy {
                $0.role == .canvas || self.observation?.stillMatches($0) == true
            }
        }
    }

    /// A frame change or a new tab with a different title invalidates approval.
    // @unchecked: A scan receives a value copy and reads only its immutable AX window handle off-main.
    private struct Binding: @unchecked Sendable {
        let focus: Focus
        let app: FrontApp
        let pid: Int32
        let window: AXUIElement?
        var frame: CGRect?
        let title: String?
        let id: UUID

        @MainActor init(scope: ControlRead, previous: Binding?, focus: Focus) throws {
            self.focus = focus
            guard let app = focus.current(), let pid = app.pid, pid != getpid() else {
                throw ControlIssue.unavailable
            }
            guard focus.allowed(app) else { throw ControlIssue.privateWindow }
            self.app = app
            self.pid = pid
            // A standalone launch needs no window. A launch later in a
            // sequence must still belong to the preceding reviewed window.
            if scope == .application, previous?.window == nil {
                window = nil
                frame = nil
                title = nil
            } else {
                guard AXIsProcessTrusted() else { throw ControlIssue.accessibility }
                guard let current = focus.window(pid), let bounds = ScreenReader.frame(of: current)
                else { throw ControlIssue.unavailable }
                window = current
                frame = bounds
                title = ScreenReader.string(current, kAXTitleAttribute)
            }
            if let previous, previous.app == app, previous.frame == frame, previous.title == title,
                Self.same(window, previous.window)
            {
                id = previous.id
            } else {
                id = UUID()
            }
        }

        private static func same(_ a: AXUIElement?, _ b: AXUIElement?) -> Bool {
            guard let a, let b else { return a == nil && b == nil }
            return CFEqual(a, b)
        }

        @MainActor var focused: Bool {
            guard focus.current() == app, focus.allowed(app) else { return false }
            guard let window else { return true }
            guard let current = focus.window(pid), CFEqual(current, window) else { return false }
            return ScreenReader.string(current, kAXTitleAttribute) == title
        }

        @MainActor var valid: Bool {
            focused && window.flatMap { ScreenReader.frame(of: $0) } == frame
        }
    }

    public static func allowed(_ front: FrontApp) -> Bool {
        guard let pid = front.pid, pid != getpid(),
            ScreenPrivacy.verdict(
                front: front, secureInput: SecureInput.isSecret(front: front),
                passwordField: false) == .look
        else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        if let field = ScreenReader.element(app, kAXFocusedUIElementAttribute) {
            AXUIElementSetMessagingTimeout(field, 0.05)
            guard ScreenReader.kind(of: field)?.secure == false else { return false }
        }
        return !FocusedField.isPassword()
    }

    public func observe(_ scope: ControlRead, matching anchor: ControlAnchor) async throws -> ControlScene {
        try Task.checkCancellation()
        guard available else { throw ControlIssue.needsCua }
        let stamp = UUID()
        revision = stamp
        // Even app launches and label-only plans require a working installation.
        // Launch checks the file again before executing it.
        if binding == nil {
            guard await connection().verified else { throw ControlIssue.needsCua }
            try Task.checkCancellation()
            guard revision == stamp else { throw ControlIssue.changed }
        }
        if let expected = anchor.window {
            guard let binding, binding.id == expected, binding.valid else { throw ControlIssue.changed }
        }
        if let pid = anchor.pid, focus.current()?.pid != pid { throw ControlIssue.changed }
        let current = try Binding(scope: scope, previous: binding, focus: focus)
        guard anchor.accepts(pid: current.pid, window: current.id) else { throw ControlIssue.changed }
        let nodes: ControlNodes?
        if scope == .controls || scope == .visual {
            let task = Task.detached(priority: .userInitiated) {
                guard let window = current.window else { throw ControlIssue.changed }
                return try ControlNodes.scan(window: window)
            }
            let result = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            guard let expected = current.window, CFEqual(expected, result.window), current.frame == result.frame
            else { throw ControlIssue.changed }
            nodes = result
        } else {
            nodes = nil
        }
        try Task.checkCancellation()
        guard revision == stamp, current.valid else { throw ControlIssue.changed }
        if anchor.field != nil {
            guard let focused = try anchor.focusedField(in: nodes?.targets ?? []),
                let focusedElement, let after = nodes?.element(for: focused),
                CFEqual(focusedElement, after)
            else { throw ControlIssue.changed }
        }
        reviewed = observation
        observation = nodes
        binding = current
        reviewedApps = apps
        apps = scope == .application ? installed() : [:]
        var targets = nodes?.targets ?? []
        image = nil
        if scope == .visual {
            guard allowsPicture else { throw ControlIssue.picture }
            guard nodes?.containsProtectedField == false else { throw ControlIssue.privateWindow }
            let window = try address(for: current, stamp: stamp)
            let picture = try await connection().capture(window)
            let base = targets
            targets = try await Task.detached(priority: .userInitiated) { try picture.targets(after: base) }.value
            try Task.checkCancellation()
            guard revision == stamp, current.valid, allowsPicture else { throw ControlIssue.changed }
            image = picture
        }
        var scene = ControlScene(
            window: current.id, pid: current.pid, app: current.app.name, targets: targets,
            applications: Array(apps.keys))
        scene.picture = image
        return scene
    }

    public func perform(_ step: ControlStep, in scene: ControlScene) async throws -> ControlReceipt {
        try Task.checkCancellation()
        guard available else { throw ControlIssue.needsCua }
        guard let binding, binding.pid == scene.pid, binding.id == scene.window, binding.valid else {
            throw ControlIssue.changed
        }
        if case .open(let app) = step { return try await open(app, from: binding) }
        if case .show = step { throw ControlIssue.unsupported }
        guard !step.needsPicture || (image != nil && allowsPicture) else { throw ControlIssue.picture }
        guard observation?.containsProtectedField != true else { throw ControlIssue.privateWindow }
        for target in [step.target, step.destination].compactMap({ $0 }) where target.role != .canvas {
            guard let fresh = observation?.element(for: target), let old = reviewed?.element(for: target),
                CFEqual(fresh, old)
            else { throw ControlIssue.changed }
        }

        let stamp = revision
        let address = try address(for: binding, stamp: stamp, step: step)
        let element = step.target.flatMap { observation?.element(for: $0) }
        let receipt = try await ControlDelivery.execute(
            step, at: address, driver: connection(), image: step.needsPicture ? image : nil,
            window: binding.window, element: element
        ) {
            guard self.revision == stamp else { return false }
            // A move changes the frame. The window itself must stay focused.
            if case .window = step { return binding.focused }
            return binding.valid
        }

        guard revision == stamp else { throw ControlIssue.changed }
        if let frame = receipt.arrangedFrame {
            // Only the measured geometry may change. Keep the same AX
            // window, title and process for the next step.
            var moved = binding
            moved.frame = frame
            guard moved.valid else { throw ControlIssue.changed }
            self.binding = moved
        }
        if receipt.verified, case .focus = step { focusedElement = element }
        return receipt
    }

    private func open(_ title: String, from origin: Binding) async throws -> ControlReceipt {
        guard let url = apps[title], reviewedApps[title] == url, url.pathExtension == "app",
            let bundle = Bundle(url: url)?.bundleIdentifier, bundle != Bundle.main.bundleIdentifier
        else { throw ControlIssue.appNotFound }
        try Task.checkCancellation()
        guard origin.valid else { throw ControlIssue.changed }
        let opened = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        for _ in 0..<16 {
            try Task.checkCancellation()
            if frontmost?.pid == opened.processIdentifier, opened.bundleIdentifier == bundle {
                return ControlReceipt("Opened \(title)", verified: true, openedPID: opened.processIdentifier)
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        return ControlReceipt("Check whether \(title) opened", verified: false)
    }
}
