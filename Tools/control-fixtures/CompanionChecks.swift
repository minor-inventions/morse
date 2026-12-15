import AppKit
import SwiftUI

@testable import Morse
@testable import MorseControl

extension InterfaceTest {
    static func verifyRoutine(in window: AXUIElement, on desktop: MacControlDesktop, fixture: String) async throws {
        let coordinator = ControlCoordinator(desktop: desktop)
        let display = coordinator.display
        let bar = FixtureBar(display: display)
        display.detached = true
        coordinator.present(in: bar)
        defer { coordinator.close() }
        let started = ContinuousClock.now
        try await bar.enter("Turn off Line Numbers then turn on Wrap Lines")
        try await wait("immediate routine", attempts: 400) {
            switch display.phase {
            case .success: return true
            case .entry, .busy: return false
            default: throw Failure.unexpected("The routine paused at \(display.phase) \(display.title)")
            }
        }
        let after = try await result(in: window, after: "automatic routine")
        guard after.targets.first(where: { $0.name == "Wrap Lines" })?.checked == true,
            after.targets.first(where: { $0.name == "Line Numbers" })?.checked == false
        else { throw Failure.unexpected("The routine reported success too early") }
        let route = desktop.useCua ? "Cua" : "native"
        print("Control routine \(fixture) via \(route) made two verified changes in \(started.duration(to: .now))")
        try await bar.press("Close Control (Esc)")
        guard !coordinator.visible, !bar.visible else {
            throw Failure.unexpected("Compact close did not dismiss Control")
        }
    }

    static func verifyDock() async throws {
        let display = ControlDisplay()
        display.detached = true
        display.app = "Editor"
        let view = NSHostingView(rootView: ControlDock(display: display))
        let panel = NSPanel(
            contentRect: CGRect(x: -30000, y: -30000, width: ControlBar.width, height: 90),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = view
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(120))
        let open = view.fittingSize
        guard open.width == ControlBar.width else { throw Failure.unexpected("The bar began at the wrong width") }
        display.phase = .listening
        try await Task.sleep(for: .milliseconds(86))
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, view.fittingSize.width < open.width {
            throw Failure.unexpected("The glass was clipped before it could shrink")
        }
        try await wait("listening bar") { view.fittingSize.width < open.width }
        let listening = view.fittingSize
        display.phase = .busy
        try await Task.sleep(for: .milliseconds(90))
        display.phase = .entry
        try await Task.sleep(for: .milliseconds(370))
        guard view.fittingSize == open else { throw Failure.unexpected("A late resize hid the editor") }
        display.phase = .busy
        try await wait("compact control") { view.fittingSize.width < listening.width }
        guard view.fittingSize.height == 42 else { throw Failure.unexpected("The compact bar blocked the desktop") }
        print(
            "Control glass resized from \(Int(open.width)) to \(Int(listening.width)) to \(Int(view.fittingSize.width)) points and handled reversal"
        )
    }

    static func verifyCompanion() async throws {
        try verifyPlacement()
        let phases: [ControlDisplay.Phase] = [
            .entry, .listening, .busy, .point, .checking(UUID(), plan: false),
            .review(UUID(), continues: false), .success,
        ]
        let expressions = phases.map { CompanionForm(phase: $0, pose: .awake, lookLeft: false) }
        let folded = CompanionForm(phase: .success, pose: .dot, lookLeft: false)
        for start in expressions + [folded] {
            for end in expressions + [folded] where start != end {
                var delta = end - start
                delta.scale(by: 0.5)
                let midway = start + delta
                guard midway != start, midway != end, (midway - end).magnitudeSquared == delta.magnitudeSquared,
                    (midway + delta) == end
                else { throw Failure.unexpected("The expression jumped to an endpoint") }
                var previous = start.center
                for sample in 1...60 {
                    var step = end - start
                    step.scale(by: Double(sample) / 60)
                    let value = start + step
                    let center = value.center
                    guard hypot(previous.x - center.x, previous.y - center.y) < 1,
                        value.head.width >= 9, value.head.height >= 9
                    else { throw Failure.unexpected("The mark broke apart during a morph") }
                    previous = center
                }
            }
        }
        guard folded.head.width == folded.head.height, folded.head.origin.x == -4.5,
            folded.center == .zero
        else { throw Failure.unexpected("Exit did not resolve into one dot") }
        let motion = CompanionMotion()
        motion.appear(reduced: false)
        try await Task.sleep(for: .milliseconds(70))
        var dismissed = false
        motion.leave(reduced: false) { dismissed = true }
        try await Task.sleep(for: .milliseconds(95))
        motion.appear(reduced: false)
        try await Task.sleep(for: .milliseconds(520))
        guard !dismissed, !motion.leaving, motion.pose == .awake else {
            throw Failure.unexpected("A pending exit hid a new session")
        }
        motion.activity(idle: true, reduced: false)
        try await wait("resting face", attempts: 135) { motion.pose == .sleeping }
        motion.activity(idle: false, reduced: false)
        guard motion.pose == .awake else { throw Failure.unexpected("Activity did not wake the face") }
        motion.leave(reduced: true) { dismissed = true }
        try await Task.sleep(for: .milliseconds(160))
        guard dismissed, motion.pose == .gone else {
            throw Failure.unexpected("Reduce Motion kept the companion visible")
        }
        print("Control companion 56 morph paths, interrupted exit, rest, wake and Reduce Motion passed")
    }

    static func verifyPlacement() throws {
        let desktop = CGRect(x: -1600, y: -420, width: 1600, height: 980)
        let dock = CGRect(x: desktop.midX - 239, y: desktop.minY + 22, width: 478, height: 76)
        for x in [desktop.minX, desktop.midX, desktop.maxX - 10] {
            for y in [desktop.minY, desktop.minY + 110, desktop.midY, desktop.maxY - 10] {
                for caption in [nil, "Listening", "Turning on Line Numbers", String(repeating: "x", count: 120)] {
                    let item = CGRect(x: x, y: y, width: 10, height: 10)
                    let panel = ControlCompanionPanel.position(near: item, on: desktop, dock: dock, caption: caption)
                    let width = ControlCompanionPanel.occupiedWidth(caption)
                    let height: CGFloat = caption == nil ? 52 : ControlCompanion.size.height
                    let ink = CGRect(x: panel.midX - width / 2, y: panel.maxY - height, width: width, height: height)
                    guard desktop.contains(ink), !ink.intersects(dock), !ink.intersects(item) else {
                        throw Failure.unexpected("Morse obscured the pointer or controls at \(x),\(y)")
                    }
                }
            }
        }
        print("Control placement passed at 48 display edges, pointer and dock positions")
    }
}
