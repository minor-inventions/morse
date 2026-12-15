import CoreGraphics
import Foundation
import MorseModels
import Testing

@testable import MorseControl

@Suite("Control drivers")
struct ControlDriverTests {
    @Test("Planning uses the chosen assistant with no execution tools, audio or screen attachment")
    func planner() async throws {
        struct Client: Assistant {
            let name = "Fixture"
            func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
                #expect(AssistantPrompt.prompt(question) == ControlPlanner.instructions)
                #expect(AssistantPrompt.said(question) == "fixture task")
                #expect(question.screen == nil && question.history.isEmpty && question.tools.isEmpty)
                return AsyncThrowingStream { continuation in
                    continuation.yield(#"{"action":"#)
                    continuation.yield(#""stop"}"#)
                    continuation.finish()
                }
            }
        }
        let reply = try await ControlPlanner.reply(to: "fixture task", with: Client())
        #expect(reply == #"{"action":"stop"}"#)
    }

    @Test("Cua may press only the unique, enabled, exact snapshot element in this window")
    func cua() throws {
        let target = ControlTarget(
            id: 1, name: "Wrap", role: .checkbox,
            frame: CGRect(x: 1, y: 2, width: 18, height: 20), checked: false)
        let row: [String: Any] = [
            "label": "Wrap", "role": "AXCheckBox", "actions": ["AXPress"], "enabled": true, "value": "0",
            "frame": ["x": 1, "y": 2, "w": 18, "h": 20], "element_token": "s00000001:1",
        ]
        var snapshot: [String: Any] = [
            "snapshot_id": "s00000001", "ui_tree_revision": 451, "pid": 23, "window_id": 155,
            "elements": [row], "truncated": false,
        ]
        let found = CuaObservation.press(in: snapshot, pid: 23, window: 155, target: target)
        #expect(found?.token == "s00000001:1" && found?.revision == 451)
        #expect(CuaObservation.press(in: snapshot, pid: 23, window: 156, target: target) == nil)
        snapshot["elements"] = [row, ["role": "AXStaticText", "label": "Wrap"]]
        #expect(CuaObservation.press(in: snapshot, pid: 23, window: 155, target: target) != nil)
        snapshot["elements"] = [row, row]
        #expect(CuaObservation.press(in: snapshot, pid: 23, window: 155, target: target) == nil)
        #expect(CuaObservation.press(in: snapshot, pid: 23, window: 155, target: target, numbered: true) == nil)
        var alternate = row
        alternate["frame"] = ["x": 1, "y": 52, "w": 18, "h": 20]
        alternate["element_token"] = "s00000001:8"
        snapshot["elements"] = [row, alternate]
        #expect(CuaObservation.press(in: snapshot, pid: 23, window: 155, target: target) == nil)
        #expect(
            CuaObservation.press(in: snapshot, pid: 23, window: 155, target: target, numbered: true)?.token
                == "s00000001:1")
        for (key, value) in [
            ("enabled", false as Any), ("label", "Wrap All" as Any), ("value", "1" as Any),
            ("element_token", "s00000002:1" as Any), ("actions", [] as [String] as Any),
        ] {
            snapshot["elements"] = [row.merging([key: value]) { _, new in new }]
            #expect(CuaObservation.press(in: snapshot, pid: 23, window: 155, target: target) == nil)
        }
        snapshot["elements"] = [row]
        snapshot["truncated"] = true
        #expect(CuaObservation.press(in: snapshot, pid: 23, window: 155, target: target) == nil)
    }
}
extension ControlDriverTests {
    @Test("Verifying a click requires evidence on the actual control")
    func pressEvidence() {
        typealias State = ControlNodes.PressState
        let selected = State(selected: true, expanded: nil)
        let collapsed = State(selected: nil, expanded: false)
        let expanded = State(selected: nil, expanded: true)
        #expect(!State.unknown.confirmed(by: .unknown))
        #expect(!State.unknown.confirmed(by: selected))
        #expect(!selected.confirmed(by: selected))
        #expect(!expanded.confirmed(by: .unknown))
        #expect(expanded.confirmed(by: collapsed))
        #expect(collapsed.confirmed(by: expanded))
        #expect(State(selected: false, expanded: nil).confirmed(by: selected))
    }
}
