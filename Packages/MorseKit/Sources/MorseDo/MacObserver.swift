import AppKit
import MorseContext

/// Looks at this Mac before each turn: checks for a password in front, then reads the target
/// app's controls (Accessibility) and captures the display its window is on (Screen
/// Recording). Without a permission it says so and goes on without that part.
public struct MacObserver: Observer {
    /// The app to work in, by name or bundle ID; nil for the app in front.
    public let target: String?

    public init(target: String? = nil) {
        self.target = target
    }

    public func observe() async throws -> Observation {
        // Nothing is read or captured while a password is being typed or a password manager
        // is in front: the whole display would show it. Checked again right before and after
        // the capture, since focus can move while the controls are read.
        let (front, app) = try await privacyCheck()
        var gaps: [String] = []
        var controls: [AppControl] = []
        var middle: CGPoint?
        if let pid = app?.pid, AXIsProcessTrusted() {
            controls = AppControls.read(pid: pid)
            middle = ScreenReader.windowFrame(pid: pid).map { CGPoint(x: $0.midX, y: $0.midY) }
        } else if app == nil {
            gaps.append(target.map { "no running app named \($0)" } ?? "no app in front")
        } else {
            gaps.append("no Accessibility, so no controls")
        }
        _ = try await privacyCheck()
        let frame = await ScreenFrame.capture(showing: middle)
        _ = try await privacyCheck()
        if frame == nil { gaps.append(ScreenPicture.isAllowed ? "the screen capture failed" : "no Screen Recording") }
        let inFront = app != nil && app?.pid == front?.pid
        return Observation(
            app: app?.name, front: inFront ? nil : front?.name,
            picture: frame.map {
                Observation.Picture(jpeg: $0.jpeg, geometry: FrameGeometry(pixels: $0.pixels, display: $0.display))
            },
            controls: controls, gaps: gaps)
    }

    /// The app in front and the target, now; throws when either shows a password.
    private func privacyCheck() async throws -> (front: FrontApp?, app: FrontApp?) {
        let (front, app) = await MainActor.run { (FrontApp.current(), Self.app(target)) }
        if Self.isPrivate(front) || (app != nil && Self.isPrivate(app)) { throw AgentError.privateScreen }
        return (front, app)
    }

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
