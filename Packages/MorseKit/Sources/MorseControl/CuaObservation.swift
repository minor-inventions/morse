import CoreGraphics
import Foundation

/// Cua's snapshot tokens never go to a model. Match both the exact native
/// Accessibility observation and Cua's representation before authorizing a press.
enum CuaObservation {
    typealias Object = [String: Any]

    struct Press {
        let token: String
        let revision: Int
    }

    static func window(in response: Object, pid: Int32, title: String, frame: CGRect) -> Int? {
        guard let windows = response["windows"] as? [Object] else { return nil }
        let matches = windows.filter {
            guard $0["pid"] as? Int == Int(pid), $0["is_on_screen"] as? Bool == true,
                let bounds = $0["bounds"] as? Object,
                let x = (bounds["x"] as? NSNumber)?.doubleValue, let y = (bounds["y"] as? NSNumber)?.doubleValue,
                let w = (bounds["width"] as? NSNumber)?.doubleValue,
                let h = (bounds["height"] as? NSNumber)?.doubleValue
            else { return false }
            let actual = $0["title"] as? String ?? ""
            return (title.isEmpty || actual.isEmpty || title == actual)
                && equal(CGRect(x: x, y: y, width: w, height: h), frame)
        }
        guard matches.count == 1 else { return nil }
        return matches[0]["window_id"] as? Int
    }

    private static func equal(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1
            && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    private static func matchesFrame(_ element: Object, _ target: ControlTarget) -> Bool {
        guard let frame = element["frame"] as? Object, let x = (frame["x"] as? NSNumber)?.doubleValue,
            let y = (frame["y"] as? NSNumber)?.doubleValue, let w = (frame["w"] as? NSNumber)?.doubleValue,
            let h = (frame["h"] as? NSNumber)?.doubleValue
        else { return false }
        return equal(CGRect(x: x, y: y, width: w, height: h), target.frame)
    }

    static func press(in response: Object, pid: Int32, window: Int, target: ControlTarget, numbered: Bool = false)
        -> Press?
    {
        token(in: response, pid: pid, window: window, target: target, numbered: numbered, press: true)
    }

    static func token(
        in response: Object, pid: Int32, window: Int, target: ControlTarget, numbered: Bool = false,
        press: Bool = false, typing: Bool = false
    ) -> Press? {
        guard response["pid"] as? Int == Int(pid), response["window_id"] as? Int == window,
            response["truncated"] as? Bool == false,
            let snapshot = response["snapshot_id"] as? String, !snapshot.isEmpty,
            let revision = response["ui_tree_revision"] as? Int,
            let elements = response["elements"] as? [Object]
        else { return nil }
        // WebKit can expose the text beside a checkbox as a second, static label.
        let matches = elements.filter {
            $0["label"] as? String == target.name
                && (!press || ($0["actions"] as? [String])?.contains("AXPress") == true)
                && (press || ($0["role"] as? String).flatMap(ControlTarget.Role.init(accessibility:)) == target.role)
                && (!numbered || matchesFrame($0, target))
        }
        guard matches.count == 1, let match = matches.first, let role = match["role"] as? String,
            ControlTarget.Role(accessibility: role) == target.role,
            target.enabled,
            matchesFrame(match, target),
            let token = match["element_token"] as? String, token.hasPrefix(snapshot + ":"),
            Int(token.dropFirst(snapshot.count + 1)) != nil
        else { return nil }
        // An NSTextView can omit AXEnabled. Only a validated insertion at the
        // current selection may use such a row. Explicitly disabled always wins.
        if match["enabled"] as? Bool != true {
            guard match["enabled"] == nil, typing, !press, target.role == .field,
                target.focused, target.selection != nil
            else { return nil }
        }
        if let checked = target.checked, match["value"] as? String != (checked ? "1" : "0") { return nil }
        return Press(token: token, revision: revision)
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
