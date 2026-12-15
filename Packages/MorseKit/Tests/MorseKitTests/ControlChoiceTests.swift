import CoreGraphics
import Foundation
import MorseControl
import Testing

@Suite("Choose a control")
@MainActor
struct ControlChoiceTests {
    final class Desktop: ControlDesktop {
        let window = UUID()
        var items: [ControlTarget] = (1...8).reversed().map { index in
            ControlTarget(
                id: index, name: index <= 2 ? "Edit" : "Item \(index)", role: .button,
                frame: CGRect(x: 55, y: index * 40, width: 100, height: 21))
        }
        var performed: [ControlStep] = []
        func observe(_ scope: ControlRead, matching anchor: ControlAnchor) async throws -> ControlScene {
            ControlScene(window: window, pid: 60, app: "Editor", targets: items)
        }
        func perform(_ step: ControlStep, in scene: ControlScene) async throws -> ControlReceipt {
            performed.append(step)
            return ControlReceipt("Changed", verified: true)
        }
    }

    @Test("Two identically labelled controls have separate numbers and still need approval")
    func duplicate() async throws {
        let desktop = Desktop()
        let session = ControlSession(desktop: desktop)
        await session.submit("Click Edit")
        let choices = try #require(session.choices)
        #expect(choices.visible.map(\.id) == [1, 2])
        #expect(session.review == nil)
        await session.submit("Click number two.")
        let step = try #require(session.review)
        #expect(step.step.target?.id == 2)
        #expect(desktop.performed.isEmpty)
        await session.approve(step.id)
        #expect(desktop.performed == [step.step])
    }

    @Test("Selecting an old number, switching pages or moving the target cannot apply a stale choice")
    func stale() async throws {
        let desktop = Desktop()
        let session = ControlSession(desktop: desktop)
        await session.submit("Show controls")
        let first = try #require(session.choices)
        #expect(first.visible.map(\.id) == [1, 2, 3, 4, 5, 6])
        session.page(first.id, forward: true)
        let second = try #require(session.choices)
        #expect(second.visible.map(\.id) == [7, 8])
        await session.choose(1, in: first.id)
        #expect(session.choices == second)
        await session.choose(1, in: second.id)
        let step = try #require(session.review)
        #expect(step.step.target?.id == 7)
        desktop.items.removeAll { $0.id == 7 }
        await session.approve(step.id)
        #expect(session.state == .failed(.changed))
        #expect(desktop.performed.isEmpty)
    }

    @Test("Numbers preserve the requested change, including the second of two switches")
    func switches() async throws {
        let desktop = Desktop()
        desktop.items = [1, 2].map { ControlTarget(id: $0, name: "Line Numbers", role: .checkbox, checked: $0 == 2) }
        let session = ControlSession(desktop: desktop)
        await session.submit("Turn on Line Numbers")
        await session.submit("Two")
        #expect(session.state == .finished("Already on · Line Numbers"))
        #expect(desktop.performed.isEmpty)
    }
}
