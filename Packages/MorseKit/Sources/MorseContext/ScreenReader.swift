import AppKit
import ApplicationServices

/// Reads apps' windows and controls through Accessibility, which Morse already holds for
/// pasting: no new permission. Never a secure field's value.
public enum ScreenReader {
    /// Some apps mark a password in the role, others in the subrole. Ask for
    /// both in one round trip, including on the dictation shortcut path.
    package static func kind(of element: AXUIElement) -> (role: String, secure: Bool)? {
        guard let values = Attributes(element, [kAXRoleAttribute, kAXSubroleAttribute]) else { return nil }
        return kind(in: values)
    }

    static func kind(in values: Attributes) -> (role: String, secure: Bool)? {
        let role = values.string(kAXRoleAttribute)
        let secure =
            role == kAXSecureTextFieldSubrole || values.string(kAXSubroleAttribute) == kAXSecureTextFieldSubrole
        guard let role else { return secure ? (kAXSecureTextFieldSubrole, true) : nil }
        return (role, secure)
    }

    /// Read related attributes in one call. An unsupported attribute may be
    /// absent, but an interrupted read invalidates the entire observation.
    package struct Attributes {
        private let values: [String: AnyObject]

        init(values: [String: AnyObject]) { self.values = values }

        package init?(_ node: AXUIElement, _ keys: [String]) {
            var result: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(node, keys as CFArray, [], &result) == .success,
                let items = result as? [AnyObject], items.count == keys.count
            else { return nil }
            var found: [String: AnyObject] = [:]
            for (key, item) in zip(keys, items) {
                if CFGetTypeID(item) == AXValueGetTypeID(), AXValueGetType(item as! AXValue) == .axError {
                    // AppKit can return .failure for an unnamed text view's description.
                    var error = AXError.success
                    guard AXValueGetValue(item as! AXValue, .axError, &error),
                        error == .attributeUnsupported || error == .noValue
                            || (error == .failure && key == kAXDescriptionAttribute)
                    else { return nil }
                } else {
                    found[key] = item
                }
            }
            values = found
        }

        var caret: Int? {
            guard let value = values[kAXSelectedTextRangeAttribute], CFGetTypeID(value) == AXValueGetTypeID() else {
                return nil
            }
            var range = CFRange()
            guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.length == 0, range.location >= 0 else {
                return nil
            }
            return range.location
        }

        package func string(_ key: String) -> String? {
            ScreenReader.text(values[key])
        }

        package var frame: CGRect? {
            guard let position = values[kAXPositionAttribute], let size = values[kAXSizeAttribute],
                CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
            else { return nil }
            var point = CGPoint.zero
            var extent = CGSize.zero
            guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
                AXValueGetValue(size as! AXValue, .cgSize, &extent)
            else { return nil }
            return CGRect(origin: point, size: extent)
        }
    }

    package static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success, let value,
            CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)  // Checked by type ID above.
    }

    package static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return text(value)
    }

    private static func text(_ value: AnyObject?) -> String? {
        let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }

    package static func frame(of element: AXUIElement) -> CGRect? {
        Attributes(element, [kAXPositionAttribute, kAXSizeAttribute])?.frame
    }
}
