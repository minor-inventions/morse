import CoreGraphics
import Foundation

/// Match a native observation to the exact Cua window and element. Only the
/// driver sees the snapshot tokens, never a planner.
enum CuaObservation {
    typealias Object = CuaDriver.Wire.Object

    // Window bounds use width/height. Element frames use w/h.
    private static func rect(_ value: Any?, width: String = "w", height: String = "h") -> CGRect? {
        guard let data = value as? Object, let x = data["x"] as? NSNumber, let y = data["y"] as? NSNumber,
            let w = data[width] as? NSNumber, let h = data[height] as? NSNumber
        else { return nil }
        return CGRect(x: x.doubleValue, y: y.doubleValue, width: w.doubleValue, height: h.doubleValue)
    }

    static func window(in response: Object, pid: Int32, title: String, frame: CGRect) -> Int? {
        guard let windows = response["windows"] as? [Object] else { return nil }
        let matches = windows.filter {
            guard $0["pid"] as? Int == Int(pid), $0["is_on_screen"] as? Bool == true,
                let bounds = rect($0["bounds"], width: "width", height: "height")
            else { return false }
            let actual = $0["title"] as? String ?? ""
            return (title.isEmpty || actual.isEmpty || title == actual)
                && equal(bounds, frame)
        }
        guard matches.count == 1 else { return nil }
        return matches[0]["window_id"] as? Int
    }

    private static func equal(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1
            && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    static func token(in response: Object, window: CuaWindow, id: Int, for step: ControlStep)
        -> (token: String, revision: Int)?
    {
        guard let target = step.target, target.enabled, response["pid"] as? Int == Int(window.pid),
            response["window_id"] as? Int == id, response["truncated"] as? Bool == false,
            let snapshot = response["snapshot_id"] as? String, !snapshot.isEmpty,
            let revision = response["ui_tree_revision"] as? Int, let elements = response["elements"] as? [Object]
        else { return nil }

        func matchesFrame(_ row: Object) -> Bool {
            guard let frame = rect(row["frame"]) else { return false }
            return equal(frame, target.frame)
        }

        func matchesLabel(_ row: Object) -> Bool {
            let label = row["label"] as? String
            if target.role != .field { return label == target.label }
            // Cua may display another field's contents as its label. A named
            // field must still have its own matching title or description.
            if !target.label.isEmpty {
                let name = row["title"] as? String ?? row["description"] as? String
                return name == target.label && label == target.label
            }
            // Only the unnamed, focused field at the verified insertion point
            // may be described by its contents or empty-state placeholder.
            guard case .type = step, matchesFrame(row),
                row["title"] == nil, row["description"] == nil
            else { return false }
            let empty = row["value"] == nil || row["value"] as? String == ""
            if row["label"] == nil { return empty }
            guard let label else { return false }
            return label == row["value"] as? String || (empty && label == row["placeholder"] as? String)
        }

        // WebKit can expose the text beside a checkbox as a second, static label.
        let matches = elements.filter { row in
            guard matchesLabel(row), !window.numbered || matchesFrame(row) else { return false }
            switch step {
            case .set, .press:
                return (row["actions"] as? [String])?.contains("AXPress") == true
            default:
                return (row["role"] as? String).flatMap(ControlTarget.Role.init(accessibility:)) == target.role
            }
        }
        guard matches.count == 1, let match = matches.first, matchesFrame(match),
            let role = match["role"] as? String, ControlTarget.Role(accessibility: role) == target.role,
            let token = match["element_token"] as? String, token.hasPrefix(snapshot + ":"),
            Int(token.dropFirst(snapshot.count + 1)) != nil
        else { return nil }
        // NSTextView can omit AXEnabled. An explicitly disabled field
        // always wins. Typing additionally requires an exact native selection.
        let enabled = match["enabled"] as? Bool == true
        switch step {
        case .type:
            guard target.focused, target.selection != nil else { return nil }
            fallthrough
        case .focus:
            guard target.role == .field, enabled || match["enabled"] == nil else { return nil }
        default:
            guard enabled else { return nil }
        }
        if let checked = target.checked, match["value"] as? String != (checked ? "1" : "0") { return nil }
        return (token, revision)
    }
}

extension ControlTarget.Role {
    init?(accessibility role: String) {
        switch role {
        case "AXButton": self = .button
        case "AXCheckBox", "AXSwitch": self = .checkbox
        case "AXLink": self = .link
        case "AXRadioButton", "AXTab": self = .tab
        case "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox": self = .field
        case "AXMenuButton", "AXPopUpButton": self = .menu
        case "AXMenuItem", "AXDisclosureTriangle", "AXCell": self = .item
        default: return nil
        }
    }
}
