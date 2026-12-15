import CoreGraphics
import Foundation

extension CuaDriver.Wire {
    /// Only these typed actions can reach the driver. There is no raw command,
    /// executable, arbitrary key chord, clipboard or background-desktop target.
    func action(_ step: ControlStep, window: CuaWindow, id: Int, image: CuaImage?, layout: CGRect?) throws {
        let (tool, args) = try Self.request(for: step, window: window, id: id, image: image, layout: layout) {
            try elements(window.pid, id)
        }
        try window.check()
        _ = try call(tool, args)
    }

    static func request(
        for step: ControlStep, window: CuaWindow, id: Int, image: CuaImage?, layout: CGRect?,
        elements: () throws -> Object
    ) throws -> (String, Object) {
        let tool: String
        var args: Object = ["pid": window.pid, "window_id": id]
        if let target = step.target {
            guard target.enabled, !target.handOff, step.destination?.handOff != true else {
                throw ControlIssue.unsupported
            }
            if let image {
                guard step.needsPicture else { throw ControlIssue.unsupported }
                let p = try image.point(for: target)
                args["x"] = p.x
                args["y"] = p.y
            } else {
                let state = try elements()
                guard let token = CuaObservation.token(in: state, window: window, id: id, for: step)
                else { throw ControlIssue.changed }
                args["element_token"] = token.token
                args["ui_tree_revision"] = token.revision
            }
        }
        switch step {
        case .press where image != nil:
            tool = "click"
            args["capture_id"] = image?.capture
        case .press, .set, .focus:
            tool = "click"
            args["action"] = "press"
        case .gesture(let kind, let source, let destination):
            switch kind {
            case .rightClick: tool = "right_click"
            case .doubleClick: tool = "double_click"
            case .drag:
                guard let destination, let image else { throw ControlIssue.picture }
                let end = try image.point(for: destination)
                tool = "drag"
                args["from_x"] = args.removeValue(forKey: "x")
                args["from_y"] = args.removeValue(forKey: "y")
                args["to_x"] = end.x
                args["to_y"] = end.y
                args["duration_ms"] = 250
                args["steps"] = 12
            case .hover:
                guard image != nil else { throw ControlIssue.picture }
                tool = "move_cursor"
                args["target"] = ["kind": "window", "pid": window.pid, "window_id": id] as Object
                args["pid"] = nil
                args["window_id"] = nil
            case .scroll(let direction):
                tool = "scroll"
                args["direction"] = direction.rawValue
                args["amount"] = 5
            case .choose(let value):
                guard image == nil, source.allowsChoice(value) else { throw ControlIssue.unsupported }
                tool = "set_value"
                args["value"] = value
            }
        case .menu(let path):
            guard (2...5).contains(path.count),
                path.allSatisfy({
                    !$0.isEmpty && $0.count <= 64 && ControlPolicy.printable($0) && !ControlPolicy.consequential($0)
                })
            else { throw ControlIssue.unsupported }
            tool = "invoke_menu"
            args["path"] = path
        case .type(_, let text):
            guard !text.isEmpty, text.utf8.count <= 4000, ControlPolicy.printable(text), image == nil
            else { throw ControlIssue.unsupported }
            tool = "type_text"
            args["text"] = text
            args["literal"] = true
        case .scroll(let direction):
            tool = "scroll"
            args["direction"] = direction.rawValue
            args["by"] = "page"
            args["amount"] = 1
        case .key(let shortcut):
            let keys = shortcut.keys
            if keys.count == 1 {
                tool = "press_key"
                args["key"] = keys[0]
            } else {
                tool = "hotkey"
                args["keys"] = keys
            }
        case .window:
            guard let layout, !layout.isEmpty else { throw ControlIssue.changed }
            tool = "set_window_frame"
            args["x"] = layout.minX
            args["y"] = layout.minY
            args["width"] = layout.width
            args["height"] = layout.height
        default: throw ControlIssue.unsupported
        }
        if !["set_window_frame", "set_value"].contains(tool) { args["delivery_mode"] = "background" }
        if !["set_window_frame", "invoke_menu", "move_cursor"].contains(tool) { args["post_action_wait"] = "none" }
        return (tool, args)
    }
}

extension ControlKey {
    var keys: [String] {
        switch self {
        case .nextTab: ["ctrl", "tab"]
        case .previousTab: ["ctrl", "shift", "tab"]
        case .newTab: ["cmd", "t"]
        case .newWindow: ["cmd", "n"]
        case .find: ["cmd", "f"]
        case .undo: ["cmd", "z"]
        case .redo: ["cmd", "shift", "z"]
        case .back: ["cmd", "["]
        case .forward: ["cmd", "]"]
        case .zoomIn: ["cmd", "="]
        case .zoomOut: ["cmd", "-"]
        case .selectAll: ["cmd", "a"]
        case .tab: ["tab"]
        case .arrowUp: ["up"]
        case .arrowDown: ["down"]
        case .arrowLeft: ["left"]
        case .arrowRight: ["right"]
        case .pageUp: ["pageup"]
        case .pageDown: ["pagedown"]
        }
    }
}
