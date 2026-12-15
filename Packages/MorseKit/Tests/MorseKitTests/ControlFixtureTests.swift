import AppKit
import Foundation
import MorseContext
import Testing

@testable import MorseControl

/// Run through just test-control. These are the only processes this test can address.
/// No mouse movement, global keypresses, screen capture or live provider is involved.
@Suite("Control in real Mac windows", .serialized)
struct ControlFixtureTests {
    static let root = ProcessInfo.processInfo.environment["MORSE_CONTROL_TEST_FIXTURES"]
    @Test(
        "One action changes the right checkbox, including in embedded web content",
        .enabled(if: root != nil), arguments: ["AppKit", "WebKit"])
    @MainActor func fixture(_ name: String) async throws {
        let folder = URL(fileURLWithPath: try #require(Self.root))
        let driver = folder.deletingLastPathComponent().appending(path: "cua/cua-driver")
        try #require(FileManager.default.isExecutableFile(atPath: driver.path), "Run just prepare-cua")
        let child = Process()
        child.executableURL = folder.appendingPathComponent("Fixture")
        child.arguments = [name]
        let output = Pipe()
        child.standardOutput = output
        try child.run()
        defer {
            if child.isRunning { child.terminate() }
            child.waitUntilExit()
        }
        let announced = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        try #require(announced == "ready \(name)\n")
        try #require(AXIsProcessTrusted(), "Needs the test host’s existing Accessibility grant")
        let pid = child.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        var windows = [AXUIElement]()
        for _ in 0..<20 {
            windows = ControlNodes.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
            if !windows.isEmpty { break }
            try await Task.sleep(for: .milliseconds(50))  // timing-ok: polls for a condition, capped
        }
        let window = try #require(
            windows.first { ControlNodes.value($0, kAXTitleAttribute) as? String == "Morse Synthetic Editor" })
        var nodes = try ControlNodes.scan(window: window)
        for _ in 0..<15 where nodes.targets.count < 2 {
            try await Task.sleep(for: .milliseconds(100))  // timing-ok: polls for a condition, capped
            nodes = try ControlNodes.scan(window: window)
        }
        let target = try #require(nodes.targets.first(where: { $0.name == "Line Numbers" }))
        #expect(target.checked == false)
        #expect(nodes.stillMatches(target))
        let front = FrontApp(name: "Editor", bundleID: "fixture", pid: pid)
        let desk = MacControlDesktop(
            installed: { [:] },
            focus: .init(
                current: { child.isRunning ? front : nil },
                window: { requested in
                    guard requested == pid, child.isRunning else { return nil }
                    let app = AXUIElementCreateApplication(pid)
                    let windows = ControlNodes.value(app, kAXWindowsAttribute) as? [AXUIElement]
                    return windows?.first {
                        ControlNodes.value($0, kAXTitleAttribute) as? String == "Morse Synthetic Editor"
                    }
                },
                allowed: { child.isRunning && $0 == front }),
            cua: CuaDriver(executable: driver))
        let session = ControlSession(desktop: desk)
        defer { session.stop() }
        await session.submit("Turn on Line Numbers")
        #expect(session.state == .finished("Turned on Line Numbers"))
        try await Task.sleep(for: .milliseconds(100))  // timing-ok: a real app redraws; opt-in fixture
        let after = try ControlNodes.scan(window: window)
        #expect(after.targets.first(where: { $0.name == "Wrap Lines" })?.checked == false)
        #expect(containsStatus(window, depth: 0))
        print("Control fixture \(name) verified a single Cua press in the right window")
        guard name == "AppKit" else { return }
        await session.submit("Type snow")
        #expect(session.state == .finished("Text inserted"))
        let initial = try ControlNodes.scan(window: window)
        let message = try #require(initial.targets.first { $0.name == "Message" })
        let field = try #require(initial.element(for: message))
        let anonymous = try #require(initial.targets.first { $0.focused && $0.name == "Text field" })
        let draft = try #require(initial.element(for: anonymous))
        #expect(ControlNodes.value(draft, kAXValueAttribute) as? String == "snow")
        await session.submit("Focus Message then type winter coats")
        #expect(session.state == .finished("Text inserted"))
        #expect(ControlNodes.value(field, kAXValueAttribute) as? String == "winter coats")
        #expect(ControlNodes.value(draft, kAXValueAttribute) as? String == "snow")
        try await movedSelection(in: field, on: desk)
        let size = try #require(initial.targets.first { $0.name == "Size" })
        let menu = try #require(initial.element(for: size))
        #expect(ControlNodes.value(menu, kAXValueAttribute) as? String == "Small")
        await session.submit("Choose Large from Size")
        #expect(session.state == .finished("Selected Large in Size"))
        #expect(ControlNodes.value(menu, kAXValueAttribute) as? String == "Large")
        await session.submit("Move this window to the left half then turn on Wrap Lines")
        let moved = try ControlNodes.scan(window: window)
        #expect(moved.frame != initial.frame)
        #expect(moved.targets.first { $0.name == "Wrap Lines" }?.checked == true)
        #expect(session.state == .finished("Turned on Wrap Lines"))
        // The bar can close as soon as a result appears. Quitting then must
        // still wait for the helper that the completed command stopped.
        session.stop()
        let cleanup = try #require(desk.stopDriver())
        await cleanup.value
        print("Cua named insertion, menu value and two-step window arrangement checked against the child")
    }

    /// Move a real selection after the review's fresh read, before Cua gets the command.
    @MainActor private func movedSelection(in field: AXUIElement, on desk: MacControlDesktop) async throws {
        func select(_ start: Int) throws {
            var range = CFRange(location: start, length: 6)
            let value = try #require(AXValueCreate(.cfRange, &range))
            try #require(
                AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, value) == .success)
            try #require(ControlNodes.selection(field) == NSRange(location: start, length: 6))
        }
        try select(0)
        let first = try await desk.read(.controls)
        let fresh = try await desk.read(.controls, after: first)
        let target = try #require(fresh.targets.first { $0.focused && $0.name == "Message" })
        try #require(target.selection == NSRange(location: 0, length: 6))
        try select(6)
        await #expect(throws: ControlIssue.changed) { @MainActor in
            _ = try await desk.perform(.type(target, "snow"), in: fresh)
        }
        #expect(ControlNodes.value(field, kAXValueAttribute) as? String == "winter coats")
    }

    private func containsStatus(_ node: AXUIElement, depth: Int) -> Bool {
        guard depth < 12 else { return false }
        if ControlNodes.value(node, kAXValueAttribute) as? String == "Line Numbers on (1)" { return true }
        let children = ControlNodes.value(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
        return children.contains { containsStatus($0, depth: depth + 1) }
    }
}
