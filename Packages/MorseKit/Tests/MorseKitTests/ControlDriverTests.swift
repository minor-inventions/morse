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

    @Test("A text view with no AXEnabled value can only supply an insertion token at a known selection")
    func textView() {
        let bounds = CGRect(x: 1, y: 2, width: 18, height: 20)
        let field = ControlTarget(
            id: 1, name: "Message", role: .field, frame: bounds, focused: true,
            selection: NSRange(location: 0, length: 0))
        var row: [String: Any] = [
            "label": "Message", "role": "AXTextArea", "frame": ["x": 1, "y": 2, "w": 18, "h": 20],
            "element_token": "s01:1",
        ]
        func token(for target: ControlTarget, typing: Bool = true) -> String? {
            let snapshot: [String: Any] = [
                "snapshot_id": "s01", "ui_tree_revision": 451, "pid": 23, "window_id": 155,
                "elements": [row], "truncated": false,
            ]
            return CuaObservation.token(in: snapshot, pid: 23, window: 155, target: target, typing: typing)?.token
        }
        #expect(token(for: field) == "s01:1")
        #expect(token(for: field, typing: false) == nil)
        #expect(token(for: .init(id: 1, name: "Message", role: .field, frame: bounds)) == nil)
        row["enabled"] = false
        #expect(token(for: field) == nil)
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
    @Test("A key, menu, scroll or hover uses the approved background window")
    func backgroundRequests() throws {
        let frame = CGRect(x: -600, y: 80, width: 600, height: 400)
        let window = CuaWindow(pid: 23, title: "Fixture", frame: frame) { true }
        func request(_ step: ControlStep, image: CuaImage? = nil) throws -> (String, [String: Any]) {
            try CuaDriver.Wire.request(for: step, window: window, id: 155, image: image, layout: nil) {
                Issue.record("No element token expected")
                return [:]
            }
        }
        for (step, tool) in [
            (ControlStep.key(.arrowDown), "press_key"), (.key(.newTab), "hotkey"),
            (.menu(["View", "Show Ruler"]), "invoke_menu"), (.scroll(.up), "scroll"),
        ] {
            let (name, args) = try request(step)
            #expect(name == tool)
            #expect(args["pid"] as? Int32 == 23 && args["window_id"] as? Int == 155)
            #expect(args["delivery_mode"] as? String == "background")
            switch step {
            case .key(.arrowDown): #expect(args["key"] as? String == "down")
            case .key(.newTab): #expect(args["keys"] as? [String] == ["cmd", "t"])
            case .menu: #expect(args["path"] as? [String] == ["View", "Show Ruler"])
            case .scroll: #expect(args["direction"] as? String == "up" && args["by"] as? String == "page")
            default: Issue.record("Unexpected action")
            }
        }
        let canvas = ControlTarget(
            id: 1, name: "Label", role: .canvas,
            frame: CGRect(x: -480, y: 160, width: 100, height: 40))
        let image = CuaImage(
            png: Data(), size: CGSize(width: 1200, height: 800), frame: frame, capture: "1", window: 155)
        let (name, args) = try request(.gesture(.hover, canvas, nil), image: image)
        let target = try #require(args["target"] as? [String: Any])
        #expect(name == "move_cursor" && target["kind"] as? String == "window")
        #expect(target["pid"] as? Int32 == 23 && target["window_id"] as? Int == 155)
        #expect(args["x"] as? CGFloat == 340 && args["y"] as? CGFloat == 200)
        #expect(throws: ControlIssue.unsupported) { _ = try request(.menu(["File", "Delete"])) }
    }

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
