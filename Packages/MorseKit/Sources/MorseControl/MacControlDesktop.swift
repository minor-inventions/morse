import AppKit
import MorseContext

/// Keeps native handles in the driver. Neither the app's UI nor a provider
/// receives an executable reference to another application's controls.
@MainActor
public final class MacControlDesktop: ControlDesktop {
    public var useCua: Bool
    public var pictures = false {
        didSet {
            if oldValue != pictures {
                stopDriver()
                image = nil
            }
        }
    }
    public var allowsPicture: Bool { useCua && pictures && ScreenPicture.isAllowed }
    private var live: CuaConnection?
    private var closing: Task<Void, Never>?
    private var image: CuaImage?
    public var cuaAvailable: Bool { cua != nil }
    private let installed: () -> [String: URL]
    private let focus: Focus
    private let cua: CuaDriver?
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

    init(installed: @escaping () -> [String: URL], focus: Focus, cua: CuaDriver?) {
        self.useCua = cua != nil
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

    private func connection() throws -> CuaConnection {
        guard useCua, let cua else { throw ControlIssue.needsCua }
        if let live { return live }
        let channel = CuaConnection(driver: cua, pictures: allowsPicture)
        live = channel
        return channel
    }

    private func address(for current: Binding, stamp: UUID, step: ControlStep? = nil) throws -> CuaWindow {
        guard let frame = current.frame else { throw ControlIssue.changed }
        return CuaWindow(pid: current.pid, title: current.title ?? "", frame: frame) { [weak self] in
            guard let self, self.revision == stamp, self.binding?.valid == true else { return false }
            if case .type(let field, _) = step {
                guard let element = self.observation?.element(for: field),
                    ControlInput.insertionPoint(in: element, target: field, pid: current.pid) != nil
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

        @MainActor var valid: Bool {
            guard focus.current() == app, focus.allowed(app) else { return false }
            guard let window else { return true }
            guard let focused = focus.window(pid), CFEqual(focused, window),
                ScreenReader.string(focused, kAXTitleAttribute) == title
            else { return false }
            return ScreenReader.frame(of: focused) == frame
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
            if ControlNodes.secure(field) { return false }
        }
        return !FocusedField.isPassword()
    }

    public func observe(_ scope: ControlRead, matching anchor: ControlAnchor) async throws -> ControlScene {
        try Task.checkCancellation()
        if let expected = anchor.window {
            guard let binding, binding.id == expected, binding.valid else { throw ControlIssue.changed }
        }
        if let pid = anchor.pid, focus.current()?.pid != pid { throw ControlIssue.changed }
        let stamp = UUID()
        revision = stamp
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
        scene.supportsCua = useCua && cuaAvailable
        return scene
    }

    public func perform(_ step: ControlStep, in scene: ControlScene) async throws -> ControlReceipt {
        try Task.checkCancellation()
        guard let binding, binding.pid == scene.pid, binding.id == scene.window, binding.valid else {
            throw ControlIssue.changed
        }
        let stamp = revision
        if useCua, step.sentThroughDriver {
            if observation?.containsProtectedField == true { throw ControlIssue.privateWindow }
            let handles = [step.target, step.destination].compactMap { $0 }
            for target in handles where target.role != .canvas {
                guard let fresh = observation?.element(for: target), let old = reviewed?.element(for: target),
                    CFEqual(fresh, old)
                else { throw ControlIssue.changed }
            }
            let address = try address(for: binding, stamp: stamp, step: step)
            let snapshot = step.needsPicture ? image : nil
            if step.needsPicture && (snapshot == nil || !allowsPicture) { throw ControlIssue.picture }
            let receipt = try await ControlDelivery.execute(
                step, at: address, driver: connection(), image: snapshot, window: binding.window,
                element: step.target.flatMap { observation?.element(for: $0) })
            if let frame = receipt.arrangedFrame {
                // Only the geometry the driver measured may change. Keep the
                // same AX window, title and process for the next step.
                var moved = binding
                moved.frame = frame
                guard revision == stamp, moved.valid else { throw ControlIssue.changed }
                self.binding = moved
            }
            return receipt
        }
        switch step {
        case .open(let app):
            return try await open(app, from: binding)
        case .scroll(let direction):
            guard let frame = binding.frame else { throw ControlIssue.changed }
            return try ControlInput.scroll(direction, pid: scene.pid, frame: frame)
        case .key(let key):
            return try ControlInput.key(key, pid: scene.pid, app: scene.app)
        case .show: throw ControlIssue.unsupported
        case .menu, .window, .gesture: throw ControlIssue.needsCua
        default: break
        }
        guard let target = step.target, let nodes = observation, nodes.stillMatches(target),
            let node = nodes.element(for: target), let approved = reviewed?.element(for: target),
            CFEqual(node, approved)
        else { throw ControlIssue.changed }
        let current: @MainActor @Sendable () -> Bool = { [weak self] in
            guard let self, self.revision == stamp, self.binding?.valid == true else { return false }
            return self.observation?.stillMatches(target) == true
        }
        switch step {
        case .focus:
            guard current() else { throw ControlIssue.changed }
            let receipt = try ControlInput.focus(node, target: target)
            if receipt.verified { focusedElement = node }
            return receipt
        case .type(_, let text):
            guard current() else { throw ControlIssue.changed }
            let receipt = try await ControlInput.type(text, in: node, target: target, pid: binding.pid)
            guard revision == stamp, binding.valid else {
                return ControlReceipt("Check the text field", verified: false)
            }
            return receipt
        case .set, .press:
            let before = ControlNodes.pressState(node)
            if useCua {
                guard !nodes.containsProtectedField else { throw ControlIssue.privateWindow }
                let numbered = nodes.targets.filter { $0.matches(target.name) }.count > 1
                let address = CuaWindow(pid: scene.pid, title: nodes.title, frame: nodes.frame, valid: current)
                let result = try await connection().press(target, numbered: numbered, at: address)
                switch result {
                case .delivered: break
                case .changed: throw ControlIssue.changed
                case .unsupported: throw ControlIssue.noMatch
                }
            } else {
                guard current() else { throw ControlIssue.changed }
                if !ControlNodes.press(node), target.checked == nil { throw ControlIssue.driver }
            }
            if case .set(_, let desired) = step {
                return await ControlNodes.verify(node, target: target, desired: desired) { [weak self] in
                    self?.revision == stamp && self?.binding?.valid == true
                }
            }
            return await verifyPress(node, target: target, before: before, stamp: stamp)
        default: throw ControlIssue.unsupported
        }
    }

    private func verifyPress(
        _ node: AXUIElement, target: ControlTarget,
        before: ControlNodes.PressState, stamp: UUID
    ) async -> ControlReceipt {
        // An unrelated control moving, a spinner appearing or a window closing
        // isn't evidence that this button did what the user wanted.
        for attempt in 0..<4 {
            guard !Task.isCancelled, revision == stamp, binding?.valid == true else { break }
            let after = ControlNodes.pressState(node)
            if before.confirmed(by: after) {
                return ControlReceipt("Clicked \(target.name)", verified: true)
            }
            if before == .unknown { break }
            if attempt < 3 { try? await Task.sleep(for: .milliseconds(50)) }
        }
        return ControlReceipt("Check \(target.name) in the app", verified: false)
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
