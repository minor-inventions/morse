import AppKit

// Accessibility is a cross-process API. Only this program's parent editor
// harness and its specially titled window are eligible, never the front app.
func read(_ element: AXUIElement, _ key: String) -> AnyObject? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
    return result
}

let parent = getppid()
let request = CommandLine.arguments[1]
let application = AXUIElementCreateApplication(parent)
AXUIElementSetMessagingTimeout(application, 0.4)
var report: [String] = []
for _ in 0..<16 {
    guard getppid() == parent, parent > 1 else { exit(4) }
    usleep(35_000)
    let windows = read(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
    guard let bar = windows.first(where: { read($0, kAXTitleAttribute) as? String == "Morse Control Fixture" })
    else {
        report = ["\(windows.count) window(s), fixture not ready"]
        continue
    }
    report = []
    var stack = [bar]
    while let element = stack.popLast(), report.count < 80 {
        let role = read(element, kAXRoleAttribute) as? String ?? ""
        let title = read(element, kAXTitleAttribute) as? String ?? ""
        let label = read(element, kAXDescriptionAttribute) as? String ?? ""
        report.append("\(role) [\(title)] [\(label)]")
        if role == kAXTextFieldRole && request == "--enter" {
            let text = CommandLine.arguments[2]
            let status = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFString)
            if status != .success { print("Input error \(status.rawValue)") }
            exit(status == .success ? 0 : 3)
        }
        if role == kAXButtonRole && (title == request || label == request) {
            let status = AXUIElementPerformAction(element, kAXPressAction as CFString)
            if status != .success { print("Press error \(status.rawValue)") }
            exit(status == .success ? 0 : 3)
        }
        stack += read(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
}
print("Missing \(request)", report.joined(separator: "\n"))
exit(2)
