import Foundation
import MorseControl
import Testing

@MainActor
@Suite("Confirm results the app cannot report")
struct ControlContinuationTests {
    final class Editor: ControlDesktop {
        var window = UUID()
        var issued: [ControlStep] = []
        var field = ControlTarget(id: 1, name: "Search", role: .field, focused: true)
        func observe(_ scope: ControlRead, matching anchor: ControlAnchor) async throws -> ControlScene {
            ControlScene(window: window, pid: 15, app: "Browser", targets: scope == .controls ? [field] : [])
        }
        func perform(_ step: ControlStep, in scene: ControlScene) async throws -> ControlReceipt {
            issued.append(step)
            if step == .key(.newTab) { window = UUID() }
            return ControlReceipt("Check the app", verified: false)
        }
    }

    @Test("After confirming a new tab, typing starts only at a known empty selection", arguments: [true, false])
    func confirm(emptyCaret: Bool) async throws {
        let editor = Editor()
        if emptyCaret {
            editor.field = .init(
                id: 1, name: "Search", role: .field, focused: true, selection: NSRange(location: 0, length: 0))
        }
        let session = ControlSession(desktop: editor)
        await session.submit("New tab then type Hello")
        let check = try #require(session.checkpoint)
        #expect(session.review == nil)
        #expect(editor.issued == [.key(.newTab)])
        await session.confirm(UUID())
        #expect(session.checkpoint?.id == check.id)
        await session.confirm(check.id)
        await session.confirm(check.id)
        if emptyCaret {
            #expect(session.review == nil)
        } else {
            let second = try #require(session.review)
            #expect(second.step == .type(editor.field, "Hello"))
            #expect(editor.issued == [.key(.newTab)])
            await session.approve(second.id)
            await session.approve(second.id)
        }
        #expect(editor.issued == [.key(.newTab), .type(editor.field, "Hello")])
        #expect(session.checkpoint == nil)
    }

    @Test("Continuing after a switch or a cancellation never reaches the next command")
    func refuseChange() async throws {
        for cancel in [true, false] {
            let editor = Editor()
            let session = ControlSession(desktop: editor)
            await session.submit("Scroll down then click Search")
            let check = try #require(session.checkpoint)
            if cancel { session.stop() } else { editor.window = UUID() }
            await session.confirm(check.id)
            #expect(session.state == (cancel ? .ready : .failed(.changed)))
            #expect(session.review == nil)
            #expect(editor.issued == [.scroll(.down)])
        }
    }

    @Test("A planned scroll needs human verification before sharing the next observation")
    func more() async throws {
        let editor = Editor()
        let session = ControlSession(desktop: editor)
        let planner = ControlPlanner(name: "Test") { input in
            if input.contains("Scroll down") { return #"{"action":"type","target":1,"text":"Hello"}"# }
            return #"{"action":"scroll","direction":"down","more":true}"#
        }
        await session.submit("Help me put a greeting into the box below")
        await session.plan(with: planner)
        let first = try #require(session.review)
        await session.approve(first.id)
        let check = try #require(session.checkpoint)
        #expect(check.provider == "Test")
        #expect(editor.issued == [.scroll(.down)])
        await session.confirm(check.id)
        #expect(session.review?.step == .type(editor.field, "Hello"))
        #expect(editor.issued == [.scroll(.down)])
    }
}
