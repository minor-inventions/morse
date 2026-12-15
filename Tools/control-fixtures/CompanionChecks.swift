import AppKit
import SwiftUI

@testable import Morse
@testable import MorseControl

extension InterfaceTest {
    static func verifyUnavailable(on desktop: MacControlDesktop) async throws {
        let coordinator = ControlCoordinator(desktop: desktop)
        let bar = FixtureBar(display: coordinator.display)
        coordinator.present(in: bar)
        defer { coordinator.close() }
        if desktop.available {
            try await bar.enter("Open Notes")
            try await wait("helper verification") { !coordinator.display.busy }
            guard coordinator.session.state == .failed(.needsCua) else {
                throw Failure.unexpected("Expected a helper error, got \(coordinator.session.state)")
            }
        }
        let state = coordinator.session.state
        coordinator.key(down: true)
        coordinator.display.send(.speak)
        coordinator.display.send(.submit)
        try await Task.sleep(for: .milliseconds(200))
        coordinator.key(down: false)
        guard coordinator.display.phase == .problem(.unavailable), !coordinator.voice.recording,
            coordinator.session.state == state, !desktop.pictures
        else { throw Failure.unexpected("A build without Cua started Control") }
        try await bar.press("Close Control")
        guard !coordinator.visible else { throw Failure.unexpected("The missing helper notice would not close") }
        print("Control refused the \(desktop.available ? "invalid" : "missing") helper and stayed quiet")
    }

    /// Delay a real planning turn until a button has interrupted it. Even a
    /// provider that ignores cancellation must never revive the old request.
    static func verifyInterruption(on desktop: MacControlDesktop) async throws {
        let coordinator = ControlCoordinator(desktop: desktop)
        let display = coordinator.display
        let bar = FixtureBar(display: display)
        defer { coordinator.close() }
        coordinator.present(in: bar)
        let field = ControlCommandField.Field()
        field.model = display
        field.setAccessibilityValue("Turn on Wrap Lines")
        display.send(.submit)
        field.setAccessibilityValue("Turn on Line Numbers")
        display.send(.submit)
        guard display.busy, display.draft == "Turn on Wrap Lines" else {
            throw Failure.unexpected("An edit or a repeated Return changed a submitted command")
        }
        display.send(.stop)
        await Task.yield()
        guard display.phase == .entry, display.draft.isEmpty, coordinator.session.state == .ready else {
            throw Failure.unexpected("Stop was unavailable before the first window read")
        }
        coordinator.close()
        print("Control consumed Return immediately and stopped before the first read")
        for detached in [true, false] {
            for keepOpen in [true, false] {
                display.detached = detached
                coordinator.present(in: bar)
                let reply = DeferredStep()
                let planner = ControlPlanner(name: "Fixture") { _ in await reply.waitForAnswer() }
                let session = coordinator.session
                let task = Task { await session.submit("Make this easier to read", local: planner) }
                defer { reply.finish() }
                try await wait("a pending plan") { display.busy && reply.waiting }
                try await Task.sleep(for: .milliseconds(380))
                bar.update(target: nil)
                try await bar.press("--geometry", text: "Stop task")
                try await bar.press(keepOpen ? "Stop task" : "Close Control")
                guard bar.visible == keepOpen, coordinator.visible == keepOpen,
                    display.phase == .entry, display.draft.isEmpty, display.title.isEmpty,
                    session.state == .ready, session.request.isEmpty, !coordinator.voice.recording
                else { throw Failure.unexpected("An interruption left the wrong session") }
                if keepOpen {
                    try await bar.press("--enter", text: "Next command")
                    try await wait("a fresh draft") { display.draft == "Next command" }
                }
                reply.finish()
                await task.value
                guard session.state == .ready, display.phase == .entry,
                    display.draft == (keepOpen ? "Next command" : "")
                else { throw Failure.unexpected("A late response revived a task or replaced the draft") }
                if keepOpen {
                    try bar.escape()
                    guard !bar.visible, !coordinator.visible else { throw Failure.unexpected("Escape after Stop") }
                }
            }
        }
        print("Control Stop kept a fresh command available, Close exited and both discarded late results")
    }

    static func verifyLabelOffer(_ coordinator: ControlCoordinator, bar: FixtureBar) async throws {
        let display = coordinator.display
        display.hasLocalModel = true
        display.useLocalModel = true
        defer { display.useLocalModel = false }
        let miss = ControlPlanner(name: "Fixture") { _ in #"{"action":"stop"}"# }
        await coordinator.session.submit("Make the editor easier to read", local: miss)
        guard display.phase == .problem(.edit), coordinator.session.canPlan else {
            throw Failure.unexpected("An automatic local miss offered the same model again")
        }
        display.send(.edit)
        try await bar.enter("Click Missing Label")
        try await wait("look or labels") { display.phase == .problem(.look) && display.offersLabels }
        try await bar.press("Use labels instead")
        try await wait("suggestion offer") { display.phase == .problem(.suggest) }
        guard !coordinator.desktop.pictures, coordinator.session.canPlan else {
            throw Failure.unexpected("Label-only help enabled screen capture or started planning")
        }
        try await bar.press("Edit command")
        try await wait("entry after labels") { display.phase == .entry }
        print("Control offered help without activating a model or requesting Screen Recording")
    }

    static func verifyDismissal() async throws {
        let display = ControlDisplay()
        display.app = "Editor"
        var actions: [String] = []
        display.send = {
            switch $0 {
            case .finish: actions.append("finish")
            case .close: actions.append("close")
            default: actions.append("unexpected")
            }
        }
        let bar = FixtureBar(display: display)
        bar.show()
        defer { bar.hide() }
        for detached in [true, false] {
            display.detached = detached
            display.phase = .entry
            bar.update(target: nil)
            try await bar.press("--moving", text: "Speak a command")
            try await Task.sleep(for: .milliseconds(370))
            bar.update(target: nil)
            try await bar.press("--geometry", text: "Speak a command")
            display.phase = .listening
            bar.update(target: nil)
            try await bar.press("--moving", text: "Finish speaking")
            try await Task.sleep(for: .milliseconds(370))
            bar.update(target: nil)
            try await bar.press("--geometry", text: "Finish speaking")
            try await bar.press("Finish speaking")
            try await bar.press("Close Control")
            try bar.escape()
            try bar.clickClose()
            try await Task.sleep(for: .milliseconds(80))
            guard actions == ["finish", "close", "close", "close"] else {
                throw Failure.unexpected("Finish, Close and Escape were routed as \(actions)")
            }
            actions.removeAll()
        }
        print("Control recording finishes separately from Close and Escape in both layouts")
    }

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
        print("Control routine \(fixture) via Cua made two verified changes in \(started.duration(to: .now))")
        try await Task.sleep(for: .milliseconds(420))
        bar.update(target: nil)
        try await bar.press("--geometry", text: "New command")
        try await bar.press("Close Control")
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
            contentRect: CGRect(x: -30000, y: -30000, width: ControlDock.width, height: 76),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = view
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(120))
        let open = view.fittingSize
        guard open.width == ControlDock.width else {
            throw Failure.unexpected("The bar began at the wrong width")
        }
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
        guard view.fittingSize.height == 42 else {
            throw Failure.unexpected("The compact bar blocked the desktop")
        }
        print(
            "Control glass resized from \(Int(open.width)) to \(Int(listening.width)) to \(Int(view.fittingSize.width)) points and handled reversal"
        )
    }

    static func verifyCommandFocus() async throws {
        let display = ControlDisplay()
        display.detached = true
        display.app = "Editor"
        let view = NSHostingView(rootView: ControlDock(display: display))
        let panel = FocusPanel(
            contentRect: .init(x: -30000, y: -30000, width: ControlDock.width, height: 76),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.contentView = view
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        for phase in [ControlDisplay.Phase.busy, .listening, .review(UUID(), continues: false)] {
            display.phase = phase
            try await Task.sleep(for: .milliseconds(110))
            display.phase = .entry
            display.focus += 1
            display.draft = "Next request"
            try await wait("command field to become first responder") {
                guard let editor = panel.firstResponder as? NSTextView, editor.isFieldEditor else { return false }
                return editor.string == display.draft && editor.selectedRange().location == display.draft.utf16.count
            }
            display.draft = ""
        }
        print("Control command field took focus after working, listening and review")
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

/// Exercise the command field's focus path without stealing the user's keyboard.
@MainActor private final class FocusPanel: NSPanel {
    override var isKeyWindow: Bool { true }
}

@MainActor private final class DeferredStep {
    private var answer: CheckedContinuation<String, Never>?
    var waiting: Bool { answer != nil }

    func waitForAnswer() async -> String {
        await withCheckedContinuation { answer = $0 }
    }

    func finish() {
        answer?.resume(returning: #"{"action":"key","key":"zoom in"}"#)
        answer = nil
    }
}
