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
        let (front, app) = await MainActor.run { (FrontApp.current(), Self.app(target)) }
        // Nothing is read or captured while a password is being typed or a password manager
        // is in front: the whole display would show it.
        for candidate in [front, app] where Self.isPrivate(candidate) { throw AgentError.privateScreen }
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
        let frame = await ScreenFrame.capture(showing: middle)
        if frame == nil { gaps.append(ScreenPicture.isAllowed ? "the screen capture failed" : "no Screen Recording") }
        return Observation(
            app: app?.name, frame: frame?.jpeg,
            geometry: frame.map { FrameGeometry(pixels: $0.pixels, display: $0.display) }, controls: controls,
            gaps: gaps)
    }

    static func isPrivate(_ app: FrontApp?) -> Bool {
        guard let app else { return false }
        let field = app.pid.map(FocusedField.isPassword(in:)) ?? false
        return ScreenPrivacy.verdict(front: app, secureInput: SecureInput.isSecret(front: app), passwordField: field)
            == .privateScreen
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
