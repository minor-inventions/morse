import AVFoundation
import AppKit
import MorseAudio
import MorseContext
import MorseSpeech
import SwiftUI

@testable import Morse
@testable import MorseControl

/// This executable links the actual Debug app. The sole target is the child it
/// launches, with no access to the user's windows, account, microphone or shortcuts.
@main @MainActor
struct InterfaceTest {
    enum Failure: Error { case unexpected(String) }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await run(); exit(0) } catch { print("Failure \(error)"); exit(1) }
        }
        app.run()
    }

    static func run() async throws {
        guard AXIsProcessTrusted() else { throw Failure.unexpected("Test host needs Accessibility") }
        try await verifyTransitions()
        try await verifyDismissal()
        try await verifyDock()
        try await verifyCommandFocus()
        try await verifyCompanion()
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        let executable = URL(fileURLWithPath: CommandLine.arguments[2])
        let speech =
            ProcessInfo.processInfo.environment["MORSE_CONTROL_SPEECH"] == "1"
            ? try await ParakeetSpeech.load(.clean, boosting: false) : nil
        for fixture in ["Fixture", "WebFixture"] {
            let modes: [CuaDriver?] =
                FileManager.default.isExecutableFile(atPath: executable.path)
                ? [nil, CuaDriver(executable: executable)] : [nil]
            for driver in modes {
                try await exercise(
                    output.appending(path: fixture), driver: driver,
                    speech: fixture == "Fixture" && driver == nil ? speech : nil)
            }
        }
    }

    /// SwiftUI may finish laying out the old set of numbers while its source
    /// has already moved to review. Exercise both directions on one hosting view.
    static func verifyTransitions() async throws {
        let display = ControlDisplay()
        let bar = FixtureBar(display: display)
        bar.show()
        defer { bar.hide() }
        for turn in 1...50 {
            display.options = (1...(turn % 6 + 1)).map { .init(name: "Item \($0)", frame: .zero) }
            display.phase = .choosing(UUID())
            bar.update(target: nil)
            try await Task.sleep(for: .milliseconds(8))
            display.options = []
            display.title = "Turn on Line Numbers"
            display.phase = .review(UUID(), continues: false)
            bar.update(target: nil)
            try await Task.sleep(for: .milliseconds(8))
        }
        print("Control interface 50 number-to-review transitions passed")
    }

    nonisolated static func window(_ pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        let windows = ControlNodes.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        return windows.first { ControlNodes.value($0, kAXTitleAttribute) as? String == "Morse Synthetic Editor" }
    }

    /// The independent assertion can wait for the disposable editor to
    /// publish a complete tree. No click or command is ever repeated.
    static func result(in window: AXUIElement, after operation: String) async throws -> ControlNodes {
        let end = ContinuousClock.now + .seconds(2)
        repeat {
            do {
                let snapshot = try ControlNodes.scan(window: window)
                if snapshot.targets.contains(where: { $0.name == "Wrap Lines" }) { return snapshot }
            } catch ControlIssue.incomplete {}
            try await Task.sleep(for: .milliseconds(60))
        } while ContinuousClock.now < end
        throw Failure.unexpected("The fixture did not report its checkbox state after \(operation)")
    }

    static func exercise(_ fixture: URL, driver: CuaDriver?, speech: (any SpeechToText)?) async throws {
        let child = Process()
        child.executableURL = fixture
        let pipe = Pipe()
        child.standardOutput = pipe
        try child.run()
        defer {
            if child.isRunning { child.terminate() }
            child.waitUntilExit()
        }
        let pid = child.processIdentifier
        let announced = String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
        guard announced.hasPrefix("ready") else { throw Failure.unexpected("Fixture didn't launch") }
        func editor(_ name: String) -> MacControlDesktop {
            let targetApp = FrontApp(name: name, bundleID: "fixture", pid: pid)
            let focus = MacControlDesktop.Focus(
                current: { child.isRunning ? targetApp : nil },
                window: { requested in requested == pid && child.isRunning ? window(pid) : nil },
                allowed: { child.isRunning && $0 == targetApp })
            return MacControlDesktop(installed: { [:] }, focus: focus, cua: driver)
        }
        let desktop = editor("Editor Settings")
        for _ in 0..<20 {
            if let window = window(pid), let nodes = try? ControlNodes.scan(window: window), nodes.targets.count >= 2 {
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        let origin = try await desktop.read(.window)
        let launch = try await desktop.read(.application, after: origin)
        guard launch.sameWindow(as: origin) else {
            throw Failure.unexpected("An app step lost the preceding window")
        }
        desktop.clear()
        if driver == nil && fixture.lastPathComponent == "Fixture" {
            try await verifyInterruption(on: desktop)
        }
        let coordinator = ControlCoordinator(desktop: desktop)
        let display = coordinator.display
        let bar = FixtureBar(display: display)
        coordinator.present(in: bar)
        defer { coordinator.close() }
        try await wait("entry") { display.phase == .entry && bar.visible }
        guard display.hasCua == (driver != nil), display.useCua == (driver != nil), desktop.useCua == display.useCua
        else {
            throw Failure.unexpected("The driver menu didn't reflect the available helper")
        }
        // Use the same action as the app menu. An unavailable driver stays off.
        display.send(.driver(true))
        guard display.useCua == (driver != nil), desktop.useCua == display.useCua else {
            throw Failure.unexpected("The driver menu disagrees with the actual click handler")
        }
        if driver != nil {
            display.send(.driver(false))
            guard !display.useCua, !desktop.useCua else { throw Failure.unexpected("Couldn't return to native clicks") }
            display.send(.driver(true))
            guard display.context == "Cua Driver", desktop.useCua else {
                throw Failure.unexpected("Couldn't select Cua")
            }
            try await verifyLabelOffer(coordinator, bar: bar)
        }
        try await bar.enter("Turn on Wrap Lines")
        try await wait("first review") { coordinator.session.review != nil }
        guard let old = coordinator.session.review, bar.target == old.step.target?.frame else {
            throw Failure.unexpected("Missing target outline")
        }
        try await bar.press("Edit command")
        try await wait("edit") { display.phase == .entry }
        if let speech {
            try await spoken(coordinator, bar: bar, engine: speech)
        } else {
            try await bar.enter("Show me where to turn on Line Numbers")
        }
        try await wait("point") { display.phase == .point }
        let original = display.draft
        try await bar.press("Review")
        try await wait("second review") { coordinator.session.review != nil }
        guard display.draft == original else { throw Failure.unexpected("Follow-up lost the original command") }
        display.send(.driver(driver == nil))
        guard desktop.useCua == (driver != nil) else { throw Failure.unexpected("A stale menu changed the driver") }
        display.send(.approve(old.id))
        guard let review = coordinator.session.review, review.id != old.id, review.step.title == "Turn on Line Numbers",
            display.title == review.step.title, bar.target == review.step.target?.frame
        else {
            throw Failure.unexpected("Stale consent or the wrong target")
        }
        let start = ContinuousClock.now
        try await bar.press("Run")
        try await wait("read-back") {
            if case .problem = display.phase { throw Failure.unexpected(display.title) }
            return display.phase == .success
        }
        guard let window = window(pid) else { throw Failure.unexpected("Fixture exited") }
        let nodes = try await result(in: window, after: "Run")
        guard nodes.targets.first(where: { $0.name == "Wrap Lines" })?.checked == false,
            nodes.targets.first(where: { $0.name == "Line Numbers" })?.checked == true,
            bar.target == nil
        else { throw Failure.unexpected("Wrong state after Run") }
        let elapsed = start.duration(to: .now)
        if fixture.lastPathComponent == "Fixture" && driver == nil {
            try await bar.press("New command")
            let long = "Type I can read the whole sentence before I decide to put these words into my note."
            try await bar.enter(long)
            try await wait("long review") { coordinator.session.review != nil }
            guard let pending = coordinator.session.review, display.needsExpansion, !display.expanded else {
                throw Failure.unexpected("A long command lost its preview")
            }
            display.send(.approve(pending.id))
            try bar.commandReturn()
            try bar.commandReturn(repeated: true)
            try await Task.sleep(for: .milliseconds(80))
            guard display.expanded, coordinator.session.review?.id == pending.id else {
                throw Failure.unexpected("Expanded or repeated approval executed a command")
            }
            try await bar.press("Edit command")
            try await wait("restored draft") { display.phase == .entry && display.draft == long && !display.expanded }
            print("Control interface expanded long text and ignored repeated approval")
            try await bar.enter("Type Hello from Morse")
            try await wait("text review") {
                if case .problem = display.phase { throw Failure.unexpected("Text review " + display.title) }
                return coordinator.session.review != nil
            }
            try bar.commandReturn()
            try await wait("insertion") {
                if case .problem = display.phase { throw Failure.unexpected("Insertion " + display.title) }
                return display.phase == .success || display.phase == .notice
            }
            let after = try ControlNodes.scan(window: window)
            guard let field = after.targets.first(where: { $0.role == .field }),
                let element = after.element(for: field),
                ControlNodes.value(element, kAXValueAttribute) as? String == "Hello from Morse"
            else { throw Failure.unexpected("Unexpected text in synthetic field") }
            print("Control interface inserted one copy into the slow text view")
            try await bar.press("New command")
            try await bar.enter("Scroll down then turn on Wrap Lines")
            try await wait("scroll review") { coordinator.session.review?.step == .scroll(.down) }
            try await bar.press("Run")
            try await wait("check result") { coordinator.session.checkpoint != nil }
            guard coordinator.session.review == nil else { throw Failure.unexpected("Automatic continuation") }
            try await bar.press("Continue")
            try await wait("continuation") { coordinator.session.review?.step.title == "Turn on Wrap Lines" }
            try await bar.press("Edit command")
            print("Control interface required confirmation, then a new review after a scroll")
        } else {
            try await bar.press("New command")
        }
        try await bar.enter("Show controls")
        try await wait("numbered controls") {
            if case .problem = display.phase { throw Failure.unexpected("Numbering " + display.title) }
            return coordinator.session.choices != nil
        }
        guard let index = display.options.firstIndex(where: { $0.name == "Wrap Lines" })
        else { throw Failure.unexpected("No number for Wrap Lines") }
        try await bar.press("Choose \(index + 1), Wrap Lines")
        try await wait("final review") { coordinator.session.review != nil }
        if driver != nil {
            try await bar.press("Run")
            guard case .performing = coordinator.session.state else {
                throw Failure.unexpected("Expected pending Cua press")
            }
            if fixture.lastPathComponent == "Fixture" {
                display.send(.stop)
                guard display.phase == .entry, display.draft.isEmpty, bar.visible,
                    coordinator.session.state == .ready, coordinator.visible
                else { throw Failure.unexpected("Stop failed to return to an empty bar") }
                try await bar.press("Close Control")
            } else {
                display.send(.close)
            }
            try await Task.sleep(for: .milliseconds(400))
        } else {
            try await bar.press("Close Control")
        }
        let stopped = try await result(in: window, after: "Close")
        guard stopped.targets.first(where: { $0.name == "Wrap Lines" })?.checked == false
        else { throw Failure.unexpected("Late press after cancellation") }
        guard !coordinator.visible, coordinator.session.review == nil, !bar.visible, display.draft.isEmpty
        else { throw Failure.unexpected("Close retained a request") }
        print(
            "Control interface \(fixture.lastPathComponent) via \(driver == nil ? "native" : "Cua") passed in \(elapsed) from Run to result"
        )
        try await verifyRoutine(in: window, on: editor("Editor"), fixture: fixture.lastPathComponent)
    }

    static func spoken(_ coordinator: ControlCoordinator, bar: FixtureBar, engine: any SpeechToText) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "morse-control-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: file) }
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["--data-format=LEF32@48000", "-o", file.path, "Show me where to turn on Line Numbers"]
        try say.run()
        while say.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        let duration = Double(try AVAudioFile(forReading: file).length) / 48_000
        coordinator.listen(
            to: try PlayedAudio(contentsOf: file), engine: engine, queue: .init(label: "trial"),
            holding: false)
        var peak = 0.0
        let start = ContinuousClock.now
        while start.duration(to: .now) < .seconds(duration + 0.2) {
            try await Task.sleep(for: .milliseconds(45))
            peak = max(peak, coordinator.display.levels.max() ?? 0)
        }
        guard peak > 0, coordinator.display.listening else { throw Failure.unexpected("No voice in the bar") }
        try await bar.press("Finish speaking")
        let released = ContinuousClock.now
        try await wait("spoken pointing", attempts: 1200) {
            switch coordinator.display.phase {
            case .point: return true
            case .busy: return false
            default:
                throw Failure.unexpected(
                    "Speech fixture \(coordinator.display.phase) \(coordinator.display.title), heard \(coordinator.display.draft)"
                )
            }
        }
        print("Control interface speech to target in \(released.duration(to: .now)), peak \(peak)")
    }

    static func wait(_ description: String, attempts: Int = 200, until ready: () throws -> Bool) async throws {
        for _ in 0..<attempts {
            if try ready() { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw Failure.unexpected("Timed out waiting for \(description)")
    }
}

@MainActor final class FixtureBar: ControlPresenting {
    let display: ControlDisplay
    var target: CGRect?
    private let view: NSHostingView<ControlDock>
    private let panel = CommandWindow(
        contentRect: NSRect(x: -30000, y: -30000, width: ControlDock.width, height: 76),
        styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
    init(display: ControlDisplay) {
        self.display = display
        view = NSHostingView(rootView: ControlDock(display: display))
        panel.title = "Morse Control Fixture"
        panel.alphaValue = 0
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.displayModel = display
        panel.contentView = view
    }
    var visible: Bool { panel.isVisible }
    func show() { panel.orderBack(nil) }
    func hide() { panel.orderOut(nil) }
    func update(target: CGRect?) {
        self.target = target
        panel.setContentSize(view.fittingSize)
    }

    func enter(_ command: String) async throws {
        try await press("--enter", text: command)
        try await InterfaceTest.wait("field to accept command") { display.draft == command }
        try await press(display.submitLabel)
    }

    /// Click in the invisible margin around the leading glyph in this fixture.
    /// These events never leave the test process or move the user's pointer.
    func clickClose() throws {
        let location = view.convert(CGPoint(x: 12, y: view.bounds.midY), to: nil)
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            guard
                let event = NSEvent.mouseEvent(
                    with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            else { throw InterfaceTest.Failure.unexpected("No fixture mouse event") }
            panel.sendEvent(event)
        }
    }

    /// Send a key equivalent only to this test panel. It never enters the system event queue.
    func escape() throws {
        guard
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53),
            panel.performKeyEquivalent(with: event)
        else { throw InterfaceTest.Failure.unexpected("The panel ignored Escape") }
    }

    func commandReturn(repeated: Bool = false) throws {
        guard
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: repeated, keyCode: 36),
            panel.performKeyEquivalent(with: event)
        else { throw InterfaceTest.Failure.unexpected("The panel ignored Command-Return") }
    }

    func press(_ label: String, text: String? = nil) async throws {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: CommandLine.arguments[1]).appending(path: "Press")
        helper.arguments = [label] + (text.map { [$0] } ?? [])
        try helper.run()
        while helper.isRunning { try await Task.sleep(for: .milliseconds(15)) }
        guard helper.terminationStatus == 0 else {
            throw InterfaceTest.Failure.unexpected("Missing bar button \(label)")
        }
    }
}
