import AppKit
import MorseContext

/// Keeps native handles in the driver. Neither the app's UI nor a provider
/// receives an executable reference to another application's controls.
@MainActor
public final class MacControlDesktop: ControlDesktop {
    public var useCua = false
    public var cuaAvailable: Bool { cua != nil }
    private let installed: () -> [String: URL]
    private let focus: Focus
    private let cua: CuaDriver?
    public var frontmost: FrontApp? { focus.current() }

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
        self.installed = installed
        self.focus = focus
        self.cua = cua
    }

    public func clear() {
        binding = nil
        observation = nil
        reviewed = nil
        apps = [:]
        reviewedApps = [:]
        revision = UUID()
    }

    /// A frame change or a new tab with a different title invalidates approval.
    private struct Binding {
        let focus: Focus
        let app: FrontApp
        let pid: Int32
        let window: AXUIElement?
        let frame: CGRect?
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

    public func observe(_ scope: ControlRead) async throws -> ControlScene {
        let stamp = UUID()
        revision = stamp
        let current = try Binding(scope: scope, previous: binding, focus: focus)
        let nodes: ControlNodes?
        if scope == .controls {
            let pid = current.pid
            let task = Task.detached(priority: .userInitiated) { [focus] in
                guard let window = focus.window(pid) else { throw ControlIssue.changed }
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
        reviewed = observation
        observation = nodes
        binding = current
        reviewedApps = apps
        apps = scope == .application ? installed() : [:]
        return ControlScene(
            window: current.id, pid: current.pid, app: current.app.name, targets: nodes?.targets ?? [],
            applications: Array(apps.keys))
    }

    public func perform(_ step: ControlStep, in scene: ControlScene) async throws -> ControlReceipt {
        try Task.checkCancellation()
        guard let binding, binding.pid == scene.pid, binding.id == scene.window, binding.valid else {
            throw ControlIssue.changed
        }
        let stamp = revision
        switch step {
        case .open(let app):
            return try await open(app, from: binding)
        case .scroll(let direction):
            guard let frame = binding.frame else { throw ControlIssue.changed }
            return try ControlInput.scroll(direction, pid: scene.pid, frame: frame)
        case .key(let key):
            return try ControlInput.key(key, pid: scene.pid, app: scene.app)
        case .show: throw ControlIssue.unsupported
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
            return try ControlInput.focus(node, target: target)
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
                guard let driver = cua else { throw ControlIssue.driver }
                let numbered = nodes.targets.filter { $0.matches(target.name) }.count > 1
                let result = try await driver.press(
                    pid: scene.pid, windowTitle: nodes.title, frame: nodes.frame, target: target,
                    numbered: numbered, valid: current)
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
                return ControlReceipt("Opened \(title)", verified: true)
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        return ControlReceipt("Check whether \(title) opened", verified: false)
    }
}
