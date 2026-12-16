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
                #expect(question.screen == nil && question.history.isEmpty && question.available.isEmpty)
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

    private let window = CuaWindow(
        pid: 23, title: "Fixture", frame: CGRect(x: -600, y: 80, width: 600, height: 400)
    ) { true }

    @Test("Focus and insertion use the verified field, even when Cua labels it with its contents")
    func textView() throws {
        let bounds = CGRect(x: 1, y: 2, width: 18, height: 20)
        let field = ControlTarget(id: 1, name: "Notes", role: .field, frame: bounds)
        func focused(_ label: String) -> ControlTarget {
            ControlTarget(
                id: 1, name: label, role: .field, frame: bounds, focused: true,
                selection: NSRange(location: 2, length: 0))
        }
        let active = focused("")
        let named = focused("Text field")
        #expect(active.name == named.name)
        #expect(throws: ControlIssue.changed) { try ControlAnchor(field: named).focusedField(in: [active]) }
        var row: [String: Any] = [
            "label": "Notes", "description": "Notes", "role": "AXTextArea", "actions": ["AXShowMenu"],
            "frame": ["x": 1, "y": 2, "w": 18, "h": 20], "element_token": "s01:1",
        ]
        // Cua also says “Notes” for this unnamed field whose contents happen to match.
        let other: [String: Any] = [
            "label": "Notes", "value": "Notes", "role": "AXTextArea",
            "frame": ["x": 22, "y": 2, "w": 18, "h": 20], "element_token": "s01:2",
        ]
        func request(_ step: ControlStep) throws -> (String, [String: Any]) {
            try CuaDriver.Wire.request(for: step, window: window, id: 155, image: nil, layout: nil) {
                [
                    "snapshot_id": "s01", "ui_tree_revision": 451, "pid": 23, "window_id": 155,
                    "elements": [row, other], "truncated": false,
                ]
            }
        }
        let (click, focus) = try request(.focus(field))
        #expect(click == "click" && focus["action"] as? String == "press")
        #expect(focus["element_token"] as? String == "s01:1")
        row["enabled"] = true
        #expect(throws: ControlIssue.changed) { _ = try request(.type(field, "hello")) }
        row["enabled"] = false
        #expect(throws: ControlIssue.changed) { _ = try request(.focus(field)) }

        let type = ControlStep.type(active, "hello")
        row["enabled"] = nil
        row["label"] = "draft"
        row["value"] = "draft"
        #expect(throws: ControlIssue.changed) { _ = try request(type) }
        row["description"] = nil
        #expect(throws: ControlIssue.changed) { _ = try request(.type(named, "hello")) }
        let (insert, args) = try request(type)
        #expect(insert == "type_text" && args["text"] as? String == "hello" && args["literal"] as? Bool == true)
        #expect(args["delivery_mode"] as? String == "background" && args["ui_tree_revision"] as? Int == 451)
        #expect(args["element_token"] as? String == "s01:1" && args["value"] == nil)
        row["label"] = nil
        row["value"] = nil
        #expect(try request(type).0 == "type_text")
        row["label"] = "Search here"
        #expect(throws: ControlIssue.changed) { _ = try request(type) }
        row["placeholder"] = "Search here"
        #expect(try request(type).0 == "type_text")
        row["enabled"] = false
        #expect(throws: ControlIssue.changed) { _ = try request(type) }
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
        func press(id: Int = 155, numbered: Bool = false) -> (token: String, revision: Int)? {
            var destination = window
            destination.numbered = numbered
            return CuaObservation.token(in: snapshot, window: destination, id: id, for: .set(target, true))
        }
        let found = press()
        let (name, args) = try CuaDriver.Wire.request(
            for: .set(target, true), window: window, id: 155, image: nil, layout: nil
        ) { snapshot }
        #expect(name == "click" && args["action"] as? String == "press")
        #expect(args["element_token"] as? String == found?.token && args["ui_tree_revision"] as? Int == 451)
        #expect(found?.token == "s00000001:1" && found?.revision == 451)
        #expect(press(id: 156) == nil)
        snapshot["elements"] = [row, ["role": "AXStaticText", "label": "Wrap"]]
        #expect(press() != nil)
        snapshot["elements"] = [row, row]
        #expect(press() == nil)
        #expect(press(numbered: true) == nil)
        var alternate = row
        alternate["frame"] = ["x": 1, "y": 52, "w": 18, "h": 20]
        alternate["element_token"] = "s00000001:8"
        snapshot["elements"] = [row, alternate]
        #expect(press() == nil)
        #expect(
            press(numbered: true)?.token
                == "s00000001:1")
        for (key, value) in [
            ("enabled", false as Any), ("label", "Wrap All" as Any), ("value", "1" as Any),
            ("element_token", "s00000002:1" as Any), ("actions", [] as [String] as Any),
        ] {
            snapshot["elements"] = [row.merging([key: value]) { _, new in new }]
            #expect(press() == nil)
        }
        snapshot["elements"] = [row]
        snapshot["truncated"] = true
        #expect(press() == nil)
    }
}
extension ControlDriverTests {
    @Test("A key, menu, scroll or hover uses the approved background window")
    func backgroundRequests() throws {
        let frame = window.frame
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
