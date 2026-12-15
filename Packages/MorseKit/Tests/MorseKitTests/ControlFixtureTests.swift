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
        .enabled(if: root != nil), arguments: ["Fixture", "WebFixture"])
    @MainActor func fixture(_ name: String) async throws {
        let folder = URL(fileURLWithPath: try #require(Self.root))
        let driver = folder.deletingLastPathComponent().appending(path: "cua/cua-driver")
        let modes: [URL?] = FileManager.default.isExecutableFile(atPath: driver.path) ? [nil, driver] : [nil]
        for mode in modes {
            try await exercise(folder.appendingPathComponent(name), driver: mode)
        }
    }

    @MainActor private func exercise(_ executable: URL, driver: URL?) async throws {
        let child = Process()
        child.executableURL = executable
        let output = Pipe()
        child.standardOutput = output
        try child.run()
        defer {
            if child.isRunning { child.terminate() }
            child.waitUntilExit()
        }
        #expect(String(decoding: output.fileHandleForReading.availableData, as: UTF8.self).hasPrefix("ready"))
        try #require(AXIsProcessTrusted(), "Needs the test host’s existing Accessibility grant")
        let pid = child.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        var windows = [AXUIElement]()
        for _ in 0..<20 {
            windows = ControlNodes.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
            if !windows.isEmpty { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let window = try #require(
            windows.first { ControlNodes.value($0, kAXTitleAttribute) as? String == "Morse Synthetic Editor" })
        var nodes = try ControlNodes.scan(window: window)
        for _ in 0..<15 where nodes.targets.count < 2 {
            try await Task.sleep(for: .milliseconds(100))
            nodes = try ControlNodes.scan(window: window)
        }
        let target = try #require(nodes.targets.first(where: { $0.name == "Line Numbers" }))
        #expect(target.checked == false)
        #expect(nodes.stillMatches(target))
        let control = try #require(nodes.element(for: target))
        let t = ContinuousClock.now
        if let driver {
            let channel = CuaConnection(driver: CuaDriver(executable: driver), pictures: false)
            defer { channel.stop() }
            let address = CuaWindow(pid: pid, title: nodes.title, frame: nodes.frame) {
                child.isRunning && child.processIdentifier == pid
            }
            let result = try await channel.press(target, numbered: false, at: address)
            #expect(result == .delivered)
        } else {
            #expect(ControlNodes.press(control))
        }
        let receipt = await ControlNodes.verify(control, target: target, desired: true)
        #expect(receipt.verified)
        try await Task.sleep(for: .milliseconds(100))
        let after = try ControlNodes.scan(window: window)
        #expect(after.targets.first(where: { $0.name == "Wrap Lines" })?.checked == false)
        #expect(containsStatus(window, depth: 0))
        if let driver, executable.lastPathComponent == "Fixture" {
            try await exerciseCommands(in: window, child: child, driver: CuaDriver(executable: driver))
        }
        print(
            "Control fixture \(executable.lastPathComponent) via \(driver == nil ? "native" : "Cua") in \(t.duration(to: .now)) including 100 ms settle"
        )
    }

    @MainActor private func exerciseCommands(in window: AXUIElement, child: Process, driver: CuaDriver) async throws {
        let pid = child.processIdentifier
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
            cua: driver)
        let session = ControlSession(desktop: desk)
        defer { session.stop() }
        let initial = try ControlNodes.scan(window: window)
        let message = try #require(initial.targets.first { $0.name == "Message" })
        let field = try #require(initial.element(for: message))
        #expect(ControlStep.type(message, "winter coats").sentThroughDriver)
        await session.submit("Focus Message then type winter coats")
        #expect(session.state == .finished("Text inserted"))
        #expect(ControlNodes.value(field, kAXValueAttribute) as? String == "winter coats")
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

    private func containsStatus(_ node: AXUIElement, depth: Int) -> Bool {
        guard depth < 12 else { return false }
        if ControlNodes.value(node, kAXValueAttribute) as? String == "Line Numbers on (1)" { return true }
        let children = ControlNodes.value(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
        return children.contains { containsStatus($0, depth: depth + 1) }
    }
}
