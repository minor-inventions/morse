import Foundation
import Testing

@testable import MorseControl

@MainActor @Suite("Routine commands start as soon as the user asks")
struct ControlRoutineTests {
    final class Desk: ControlDesktop {
        var window = UUID()
        var app = "Editor"
        var targets: [ControlTarget] = [
            .init(id: 1, name: "Line Numbers", role: .checkbox, checked: false),
            .init(id: 2, name: "Wrap Lines", role: .checkbox, checked: true),
        ]
        var actions: [ControlStep] = []
        var reads = 0
        var onRead: ((Int) -> Void)?
        var verified = true
        var pid: Int32 = 42
        var opened: Int32?
        func observe(_ scope: ControlRead) async throws -> ControlScene {
            reads += 1
            onRead?(reads)
            return .init(window: window, pid: pid, app: app, targets: targets, applications: ["Editor", "Notes"])
        }
        func perform(_ step: ControlStep, in scene: ControlScene) async throws -> ControlReceipt {
            actions.append(step)
            return .init(step.title, verified: verified, openedPID: opened)
        }
    }

    @Test("Two explicit settings execute immediately and each gets its own fresh check")
    func automatic() async {
        let desk = Desk()
        let session = ControlSession(desktop: desk, mode: .routine)
        var activity: [String] = []
        session.onChange = { if case .performing(let title) = $0 { activity.append(title) } }
        await session.submit("Please turn on Line Numbers then turn off Wrap Lines")
        #expect(desk.actions == [.set(desk.targets[0], true), .set(desk.targets[1], false)])
        #expect(desk.reads == 4)
        #expect(activity == ["Turn on Line Numbers", "Turn off Wrap Lines"])
        #expect(session.state == .finished("Turn off Wrap Lines"))
    }

    @Test("The new setting cannot fire if the app changed during the previous step")
    func changed() async {
        let desk = Desk()
        let session = ControlSession(desktop: desk, mode: .routine)
        desk.onRead = { [weak desk] index in if index == 3 { desk?.window = UUID() } }
        await session.submit("Turn on Line Numbers then turn off Wrap Lines")
        #expect(desk.actions.count == 1)
        #expect(session.state == .failed(.changed))
    }

    @Test("A requested launch only continues in the app that actually opened", arguments: [true, false])
    func handover(_ sameApp: Bool) async {
        let desk = Desk()
        desk.opened = 72
        let session = ControlSession(desktop: desk, mode: .routine)
        desk.onRead = { [weak desk] index in
            if index == 3 {
                desk?.app = "Notes"
                desk?.window = UUID()
                desk?.pid = sameApp ? 72 : 84
            }
        }
        await session.submit("Open Notes then turn on Line Numbers")
        #expect(desk.actions.count == (sameApp ? 2 : 1))
        if !sameApp { #expect(session.state == .failed(.changed)) }
    }

    @Test("Arranging a window permits its new frame, never another window of the same app", arguments: [true, false])
    func arrangedWindow(_ sameWindow: Bool) async {
        let desk = Desk()
        let session = ControlSession(desktop: desk, mode: .routine)
        desk.onRead = { [weak desk] count in
            if count == 3 && !sameWindow { desk?.window = UUID() }
        }
        await session.submit("Move this window to the left half then turn on Line Numbers")
        #expect(desk.actions.first == .window(.left))
        #expect(desk.actions.count == (sameWindow ? 2 : 1))
        if !sameWindow { #expect(session.state == .failed(.changed)) }
    }

    @Test("A revoked provider cannot carry out an earlier suggestion")
    func cancelledProvider() async throws {
        let desk = Desk()
        let session = ControlSession(desktop: desk, mode: .routine)
        let planner = ControlPlanner(name: "Fixture", picture: false, allowed: { desk.verified }) { _, _ in
            #"{"action":"uncheck","target":2}"#
        }
        await session.submit("Make this easier to read", local: planner)
        let review = try #require(session.review)
        desk.verified = false
        await session.approve(review.id)
        #expect(session.state == .failed(.changed))
        #expect(desk.actions.isEmpty)
    }

    @Test("A planner cannot replay an earlier step when the rest of a routine needs help")
    func noReplay() async throws {
        let desk = Desk()
        let session = ControlSession(desktop: desk, mode: .routine)
        desk.targets.append(.init(id: 3, name: "Next", role: .button))
        await session.submit("Click Next then turn on Line Numbers then turn on Ruler")
        try #require(session.canPlan)
        let planner = ControlPlanner(name: "Fixture") { input in
            let json = try JSONSerialization.jsonObject(with: Data(input.utf8)) as? [String: Any]
            #expect(json?["previous"] as? [String] == ["Click Next", "Turn on Line Numbers"])
            return #"{"action":"press","target":3}"#
        }
        await session.plan(with: planner)
        #expect(session.state == .failed(.provider))
        #expect(desk.actions == [.press(desk.targets[2]), .set(desk.targets[0], true)])
        await session.submit("Click Next")
        #expect(desk.actions.count == 3)
    }

    @Test("Interruption during final validation cancels this step and the rest")
    func stop() async {
        let desk = Desk()
        let session = ControlSession(desktop: desk, mode: .routine)
        desk.onRead = { [weak session] index in if index == 2 { session?.stop() } }
        await session.submit("Turn on Line Numbers then turn off Wrap Lines")
        #expect(desk.actions.isEmpty)
        #expect(session.state == .ready)
    }

    @Test(
        "Consequential actions stay in human hands even when requested by name",
        arguments: [
            "Send", "Buy now", "Delete", "Sign out", "Change account", "Remove member", "Grant Access", "Publish",
            "Upgrade plan", "Empty Trash", "Enable billing", "Turn off security",
        ])
    func sensitive(_ title: String) async {
        let desk = Desk()
        let target = ControlTarget(id: 1, name: title, role: .button)
        desk.targets = [target]
        let session = ControlSession(desktop: desk, mode: .routine)
        await session.submit("Click " + title)
        #expect(session.state == .pointing(target))
        #expect(!session.canFollow)
        await session.submit("Do it")
        #expect(desk.actions.isEmpty)
        #expect(session.review == nil)
    }

    @Test("An unknown result breaks a routine. Cancel does not fall through")
    func uncertain() async {
        let desk = Desk()
        desk.verified = false
        let session = ControlSession(desktop: desk, mode: .routine)
        await session.submit("Scroll down then turn off Wrap Lines")
        #expect(session.checkpoint != nil)
        #expect(desk.actions == [.scroll(.down)])
        session.stop()
        #expect(desk.actions.count == 1)
    }

    @Test("Pointing, partial matches and ambiguous choices cannot start work")
    func restraint() async {
        let desk = Desk()
        let session = ControlSession(desktop: desk, mode: .routine)
        await session.submit("Show me where to turn on Line Numbers")
        #expect(session.canFollow)
        await session.submit("Click Line")
        #expect(session.state == .failed(.noMatch))
        desk.targets.append(.init(id: 3, name: "Line Numbers", role: .checkbox, checked: false))
        await session.submit("Turn on Line Numbers")
        #expect(session.choices != nil)
        #expect(desk.actions.isEmpty)
    }

    @Test("Literal insertion can run, replacing a selection or typing into a shell waits")
    func text() async {
        let desk = Desk()
        let session = ControlSession(desktop: desk, mode: .routine)
        for (app, count) in [("Editor", 1), ("Terminal", 0), ("Notes", 0)] {
            desk.app = app
            desk.targets = [
                .init(
                    id: 1, name: "Search", role: .field, focused: true, selection: NSRange(location: 2, length: count))
            ]
            await session.submit("Type blue skies")
            #expect((session.review == nil) == (app == "Notes"))
        }
        #expect(desk.actions == [.type(desk.targets[0], "blue skies")])
    }

    @Test("An unfamiliar button or text a planner invented still gets a preview")
    func suggested() async {
        let desk = Desk()
        let session = ControlSession(desktop: desk, mode: .routine)
        desk.targets = [.init(id: 1, name: "Proceed", role: .button)]
        await session.submit("Click Proceed")
        #expect(session.review?.step == .press(desk.targets[0]))
        desk.targets = [
            .init(id: 1, name: "Search", role: .field, focused: true, selection: NSRange(location: 0, length: 0))
        ]
        let planner = ControlPlanner(name: "Test") { _ in
            #"{"action":"type","target":1,"text":"surprise"}"#
        }
        await session.submit("Find my shopping list", local: planner)
        #expect(session.review?.step == .type(desk.targets[0], "surprise"))
        #expect(desk.actions.isEmpty)
    }
}
