import AppKit
import Foundation
import MorseContext
import Testing

@testable import MorseControl

/// No actual desktop is read. Only the command's child window may be named.
@MainActor @Suite("Control with no Accessibility buttons", .serialized)
struct CuaCanvasTests {
    nonisolated static let root = ProcessInfo.processInfo.environment["MORSE_CUA_CANVAS"]

    nonisolated static func window(_ pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        let windows = ControlNodes.value(app, kAXWindowsAttribute) as? [AXUIElement]
        return windows?.first { ControlNodes.value($0, kAXTitleAttribute) as? String == "Morse Synthetic Canvas" }
    }

    @Test(
        "Morse sees labels on a painted canvas, Cua clicks the chosen one, and the child reports only one press",
        .enabled(if: root != nil))
    func pixels() async throws {
        try #require(CGPreflightScreenCaptureAccess() && AXIsProcessTrusted())
        let folder = URL(fileURLWithPath: try #require(Self.root))
        let file = folder.deletingLastPathComponent().appending(path: "cua/cua-driver")
        try #require(FileManager.default.isExecutableFile(atPath: file.path))
        let child = Process()
        child.executableURL = folder.appending(path: "CanvasFixture")
        let pipe = Pipe()
        child.standardOutput = pipe
        try child.run()
        defer {
            if child.isRunning { child.terminate() }
            child.waitUntilExit()
        }
        let output = pipe.fileHandleForReading
        try #require(String(decoding: output.availableData, as: UTF8.self).hasPrefix("ready"))
        let pid = child.processIdentifier
        // NSApplicationMain can finish publishing the window after the
        // child has signalled that the test drawing is ready.
        let deadline = ContinuousClock.now + .seconds(3)
        while Self.window(pid) == nil && child.isRunning && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(35))  // timing-ok: polls for a condition, capped
        }
        let window = try #require(Self.window(pid))
        let nodes = try ControlNodes.scan(window: window)
        #expect(!nodes.targets.contains { $0.name == "Apricot" })
        let driver = CuaDriver(executable: file)
        try #require(driver.verified)
        let link = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        defer { try? FileManager.default.removeItem(at: link) }
        #expect(!CuaDriver(executable: link).verified)
        let wire = CuaConnection(driver: driver, pictures: true)
        defer { wire.stop() }
        let address = CuaWindow(pid: pid, title: nodes.title, frame: nodes.frame) {
            child.isRunning && child.processIdentifier == pid
        }
        let first = try await wire.capture(address)
        let targets = try first.targets(after: [])
        let apricot = try #require(targets.first { $0.name == "Apricot" })
        let basket = try #require(targets.first { $0.name == "Basket" })
        #expect(apricot.frame.midX < basket.frame.midX)
        let covered = [
            ControlTarget(id: 1, name: "Apricot — submit order", role: .button, frame: apricot.frame),
            ControlTarget(id: 2, name: "Empty basket", role: .button, frame: basket.frame, enabled: false),
        ]
        let merged = try first.targets(after: covered)
        #expect(merged.starts(with: covered))
        #expect(!merged.contains { $0.role == .canvas && ["Apricot", "Basket"].contains($0.name) })
        let start = ContinuousClock.now
        try await wire.perform(.press(apricot), at: address, image: first)
        try await Task.sleep(for: .milliseconds(120))  // timing-ok: a real app redraws; opt-in fixture
        let second = try await wire.capture(address)
        let updated = try second.targets(after: [])
        #expect(updated.contains { $0.name == "Marked" })
        #expect(!updated.contains { $0.name == "Apricot" })
        print("Cua visual click to OCR readback in \(start.duration(to: .now))")
        await #expect(throws: ControlIssue.changed) {
            try await wire.perform(.press(apricot), at: address, image: first)
        }
        let app = FrontApp(name: "Canvas", bundleID: "fixture", pid: pid)
        let desktop = MacControlDesktop(
            installed: { [:] },
            focus: .init(
                current: { child.isRunning ? app : nil },
                window: { $0 == pid && child.isRunning ? Self.window(pid) : nil },
                allowed: { child.isRunning && $0 == app }),
            cua: driver)
        let session = ControlSession(desktop: desktop)
        defer { session.stop() }
        var looks = 0
        session.onChange = { if case .looking = $0 { looks += 1 } }
        await session.submit("Drag Marked to Basket")
        try #require(session.canLook && looks == 0)
        desktop.pictures = true
        await session.look()
        try #require(session.state == .uncertain("Drag Marked to Basket"))
        #expect(looks == 1)
        try await Task.sleep(for: .milliseconds(150))  // timing-ok: a real app redraws; opt-in fixture
        let after = try await wire.capture(address)
        #expect(try after.targets(after: []).contains { $0.name == "Moved" })
        for (text, title) in [
            ("Right click Marked", "Right-click Marked"), ("Scroll down in Marked", "Scroll down in Marked"),
            ("Double click Moved", "Double-click Moved"),
        ] {
            await session.submit(text)
            try #require(session.state == .uncertain(title))
        }
        try await Task.sleep(for: .milliseconds(150))  // timing-ok: a real app redraws; opt-in fixture
        child.terminate()
        child.waitUntilExit()
        let events = String(decoding: try output.readToEnd() ?? Data(), as: UTF8.self)
        #expect(events.contains("marked\n"))
        #expect(events.contains("moved\n"))
        #expect(!events.contains("cleared"))
        #expect(events.contains("scrolled"))
        #expect(events.contains("context"))
        #expect(events.contains("down 2 "))
        #expect(events.components(separatedBy: "down ").count == 5)
        let cleanup = try #require(wire.stop())
        await cleanup.value
        #expect(wire.stop() == nil)
        await #expect(throws: CancellationError.self) { _ = try await wire.capture(address) }
    }
}
