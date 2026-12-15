import AppKit

// Accessibility is a cross-process API. Only this program's parent editor
// harness and its specially titled window are eligible, never the front app.
func read(_ element: AXUIElement, _ key: String) -> AnyObject? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
    return result
}

func frame(_ element: AXUIElement) -> CGRect? {
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard let position = read(element, kAXPositionAttribute), let bounds = read(element, kAXSizeAttribute),
        CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(bounds) == AXValueGetTypeID(),
        AXValueGetValue(position as! AXValue, .cgPoint, &origin),
        AXValueGetValue(bounds as! AXValue, .cgSize, &size)
    else { return nil }
    return CGRect(origin: origin, size: size)
}

let parent = getppid()
let request = CommandLine.arguments[1]
let measuring = request == "--geometry" || request == "--moving"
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
    var buttons: [String: CGRect] = [:]
    while let element = stack.popLast(), report.count < 80 {
        let role = read(element, kAXRoleAttribute) as? String ?? ""
        let title = read(element, kAXTitleAttribute) as? String ?? ""
        let label = read(element, kAXDescriptionAttribute) as? String ?? ""
        report.append("\(role) [\(title)] [\(label)]")
        if measuring, role == kAXButtonRole {
            buttons[label.isEmpty ? title : label] = frame(element)
        }
        if role == kAXTextFieldRole && request == "--enter" {
            let text = CommandLine.arguments[2]
            let status = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFString)
            if status != .success { print("Input error \(status.rawValue)") }
            exit(status == .success ? 0 : 3)
        }
        if (role == kAXButtonRole || role == "AXLink") && (title == request || label == request) {
            let status = AXUIElementPerformAction(element, kAXPressAction as CFString)
            if status != .success { print("Press error \(status.rawValue)") }
            exit(status == .success ? 0 : 3)
        }
        stack += read(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    if measuring, let window = frame(bar), let close = buttons["Close Control"],
        let action = buttons[CommandLine.arguments[2]]
    {
        let clearance = action.minX - close.maxX
        // Close stays at the leading edge, centered in the 42 pt capsule.
        // During a morph the panel can be wider than the moving glass.
        let aligned = abs(close.midX - window.minX - 22) <= 0.5 && abs(close.midY - action.midY) <= 1
        // AX subtracts fractional positions during a morph. Account for the last
        // representable bit of that subtraction (e.g. 27.999999999999986 pt).
        let rounding = max(close.maxX.ulp, close.maxY.ulp)
        guard window.contains(close), min(close.width, close.height) + rounding >= 28, clearance > 0,
            request == "--moving" || (aligned && clearance >= 18)
        else {
            print("Unexpected Close frame \(close), action \(action), panel \(window)")
            exit(3)
        }
        print("Control \(CommandLine.arguments[2]) and Close have \(Int(clearance)) pt between their targets")
        exit(0)
    }
}
print("Missing \(request)", report.joined(separator: "\n"))
exit(2)
