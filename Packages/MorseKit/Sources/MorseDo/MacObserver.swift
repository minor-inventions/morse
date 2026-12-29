import AppKit
import MorseContext
import Synchronization

/// Looks at this Mac before each turn: checks for a password in front, then reads the target
/// app's controls (Accessibility) and captures the display its window is on (Screen
/// Recording). Without a permission it says so and goes on without that part.
public struct MacObserver: Observer {
    /// The app to work in, by name or bundle ID; nil for the app in front.
    public let target: String?
    /// The app the last `open` opened in, by bundle ID or name: it's worked in from then on,
    /// since macOS may leave it behind the app in front.
    private let opened = Opened()

    private final class Opened: Sendable {
        let app = Mutex<String?>(nil)
    }

    let watchWindows: Bool
    private let identifyWindow: Bool

    public init(target: String? = nil, watchWindows: Bool = false, identifyWindow: Bool = false) {
        self.identifyWindow = identifyWindow
        self.watchWindows = watchWindows
        self.target = target
    }

    public func follow(_ opened: OpenTarget) async {
        let app: String? = await MainActor.run {
            switch opened {
            case .app(let name):
                let app = Opener.appName(name)
                return app.lowercased() == "claude code" ? Opener.claudeID : app
            case .web(let url), .mail(let url):
                return NSWorkspace.shared.urlForApplication(toOpen: url).flatMap { Bundle(url: $0)?.bundleIdentifier }
            case .gmail(let link):
                return NSWorkspace.shared.urlForApplication(toOpen: link.url).flatMap {
                    Bundle(url: $0)?.bundleIdentifier
                }
            }
        }
        if let app { self.opened.app.withLock { $0 = app } }
    }

    /// The app looks go to now: the one the last `open` opened in, or the target.
    func current() async -> FrontApp? {
        let opened = opened.app.withLock { $0 }
        return await MainActor.run { opened.flatMap { Self.app($0) } ?? Self.app(target) }
    }

    public func check() async throws {
        _ = try await privacyCheck(opened.app.withLock { $0 } ?? target)
    }

    /// Browser keys need only the identity and focus, never page contents or a screenshot.
    public func observeBrowser() async throws -> Sight {
        let (front, app) = try await privacyCheck(target)
        guard let app, let pid = app.pid, front == app, let id = app.bundleID,
            BrowserShortcut.browsers.contains(id),
            let focus = try await browserFocus(app, pid: pid),
            !focus.secure, let frame = focus.window, !frame.isEmpty, ScreenReader.windowFrame(pid: pid) == frame,
            try await privacyCheck(target).front == app
        else { return Sight(app: nil) }
        var sight = Sight(app: app.name, pid: pid, windowFrame: frame)
        sight.browser = .init(app: app, focus: focus)
        return sight
    }

    /// A fresh Chrome tab can expose its window before its focused element. Ask
    /// Chrome for Accessibility once and wait only for observation, never retry a key.
    private func browserFocus(_ app: FrontApp, pid: Int32) async throws -> ScreenReader.Focus? {
        if let focus = ScreenReader.focusNow(pid: pid) { return focus }
        guard app.bundleID == "com.google.Chrome", let window = ScreenReader.focusedWindow(pid: pid) else {
            return nil
        }
        let chrome = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(chrome, 0.1)
        _ = ScreenReader.string(chrome, kAXRoleAttribute)
        ScreenReader.describeFully(window)
        AXUIElementSetAttributeValue(chrome, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(600))
        repeat {
            try await Task.sleep(for: .milliseconds(50))
            guard try await privacyCheck(target).front == app,
                let current = ScreenReader.focusedWindow(pid: pid), CFEqual(window, current)
            else { return nil }
            if let focus = ScreenReader.focusNow(pid: pid) { return focus }
        } while ContinuousClock.now < deadline
        return nil
    }

    public func observeControls() async throws -> Sight { try await observe(capture: false) }

    public func observe() async throws -> Sight { try await observe(capture: true) }

    private func observe(capture: Bool) async throws -> Sight {
        // Nothing is read or captured while a password is being typed or a password manager
        // is in front: the whole display would show it. Checked again right before and after
        // the capture, since focus can move while the controls are read.
        try Task.checkCancellation()
        var target = opened.app.withLock { $0 } ?? self.target
        var (_, app) = try await privacyCheck(target)
        if app == nil, target != self.target {
            // What it opened in isn't running (yet): back to what was asked.
            target = self.target
            (_, app) = try await privacyCheck(target)
        }
        if let target, app == nil { throw AgentError.noApp(target) }
        var gaps: [String] = []
        var look = AppControls.Look()
        var windowFrame: CGRect?
        var window: String?
        let handles = AppControls.Handles()
        if ScreenPrivacy.isMorse(app?.bundleID) {
            // Its windows hold what the user said; the capture leaves them out too.
            gaps.append("Morse's own windows are never read")
        } else if let pid = app?.pid, AXIsProcessTrusted() {
            look = AppControls.look(pid: pid, into: handles)
            // A dropped take's early look stops here: nothing more is read or captured.
            try Task.checkCancellation()
            windowFrame = ScreenReader.windowFrame(pid: pid)
            window = ScreenReader.windowTitle(pid: pid)
        } else if app == nil {
            gaps.append("no app in front")
        } else {
            gaps.append("no Accessibility, so no controls")
        }
        try Task.checkCancellation()
        let checked = try await privacyCheck(target)
        try Self.requireTarget(app, after: checked)
        try Task.checkCancellation()
        if !capture {
            return Sight(
                app: app?.name, pid: app?.pid, window: window, windowFrame: windowFrame,
                front: Self.elsewhere(app: app, front: checked.front),
                controls: look.controls, words: look.words, partial: look.partial, gaps: gaps, handles: handles)
        }
        var candidate: CuaWindowRef?
        if watchWindows || identifyWindow, let pid = app?.pid, let windowFrame {
            candidate = WindowWatch.focused(pid: pid, frame: windowFrame)
        }
        // Read beside the capture, so it adds nothing to the look.
        let pagePid = look.controls.isEmpty ? nil : app?.pid
        async let page = pagePid.flatMap { PageLoad.read(pid: $0) }
        let frame = await ScreenFrame.capture(showing: windowFrame.map { CGPoint(x: $0.midX, y: $0.midY) })
        let signs = await page
        try Task.checkCancellation()
        let final = try await privacyCheck(target)
        try Self.requireTarget(app, after: final)
        try Task.checkCancellation()
        let front = final.front
        if frame == nil { gaps.append(ScreenFrame.isAllowed ? "the screen capture failed" : "no Screen Recording") }
        var sight = Sight(
            app: app?.name, pid: app?.pid, window: window, windowFrame: windowFrame,
            front: Self.elsewhere(app: app, front: front),
            picture: frame.map {
                Sight.Picture(jpeg: $0.jpeg, geometry: FrameGeometry(pixels: $0.pixels, display: $0.display))
            },
            controls: look.controls, words: look.words, partial: look.partial, gaps: gaps,
            handles: look.controls.isEmpty ? nil : handles)
        sight.page = signs
        sight.resumeWindow = candidate
        if watchWindows, let candidate, !candidate.isPrivate, candidate.bounds == windowFrame,
            candidate.pid == front?.pid, frame?.display.contains(candidate.bounds) == true
        {
            sight.settleWindow = candidate
        }
        return sight
    }

    /// Never pair one process's controls with another process's frame. A named
    /// background target can stay put while the foreground process changes.
    static func requireTarget(_ original: FrontApp?, after check: (front: FrontApp?, app: FrontApp?)) throws {
        guard original?.pid == check.app?.pid else { throw AgentError.stopped }
    }

    /// Where keys and typing go when it isn't `app`, the controls' owner, as last seen: the
    /// front app's name, or "an unknown app" when none could be read. Nil only when `app`
    /// is confirmed in front, or there is no `app` to compare.
    static func elsewhere(app: FrontApp?, front: FrontApp?) -> String? {
        guard let app else { return nil }
        if let pid = app.pid, pid == front?.pid { return nil }
        return front?.name ?? "an unknown app"
    }

    /// The app in front and the target, now; throws when either shows a password.
    private func privacyCheck(_ target: String?) async throws -> (front: FrontApp?, app: FrontApp?) {
        let (front, app) = await MainActor.run {
            let front = FrontApp.current()
            return (front, target == nil ? front : Self.app(target))
        }
        // The target is checked apart only when it isn't the app in front.
        let apart = app != nil && (app?.pid == nil || app?.pid != front?.pid)
        if Self.isPrivate(front) || (apart && Self.isPrivate(app)) {
            // macOS's own password prompt: say to answer it.
            throw SystemPrompt.isShowing() ? AgentError.systemPrompt : .privateScreen
        }
        return (front, app)
    }

    /// Whether a password shows in front now, as a look would refuse: for marks left on screen.
    @MainActor public static func passwordInFront() -> Bool { isPrivate(FrontApp.current()) }

    /// Fails closed: with no app in front, secure input being on is enough
    /// (`SecureInput.isSecret`).
    static func isPrivate(
        _ app: FrontApp?, secret: (FrontApp?) -> Bool = SecureInput.isSecret(front:),
        passwordField: (Int32) -> Bool = FocusedField.isPassword(in:)
    ) -> Bool {
        let field = app?.pid.map(passwordField) ?? false
        return ScreenPrivacy.verdict(front: app, secureInput: secret(app), passwordField: field) == .privateScreen
    }

    /// The running app named `target` (its name or bundle ID), or the app in front.
    @MainActor static func app(_ target: String?) -> FrontApp? {
        guard let target else { return FrontApp.current() }
        let running = NSWorkspace.shared.runningApplications.first { app in
            app.bundleIdentifier?.caseInsensitiveCompare(target) == .orderedSame
                || app.localizedName?.caseInsensitiveCompare(target) == .orderedSame
        }
        return running.map {
            FrontApp(name: $0.localizedName ?? target, bundleID: $0.bundleIdentifier, pid: $0.processIdentifier)
        }
    }
}
