// Times an Accessibility walk of each running app's focused window: how many elements
// have a frame and a label, and how long the walk takes. Prints counts and timings only,
// never what the elements say. Checks trust without prompting; exits if not trusted.
import AppKit
import ApplicationServices

let trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false] as CFDictionary)
print("trusted:", trusted)
guard trusted else { exit(0) }

func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}
struct Count { var all = 0; var framed = 0; var labelled = 0; var depth = 0 }
func walk(_ e: AXUIElement, _ c: inout Count, depth: Int, deadline: Date) {
    guard c.all < 5000, Date() < deadline else { return }
    c.all += 1; c.depth = max(c.depth, depth)
    if attr(e, kAXPositionAttribute) != nil, attr(e, kAXSizeAttribute) != nil { c.framed += 1 }
    let label = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].contains { (attr(e, $0) as? String).map { !$0.isEmpty } ?? false }
    if label { c.labelled += 1 }
    if let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] { for k in kids { walk(k, &c, depth: depth + 1, deadline: deadline) } }
}
// Password managers are skipped, as Morse's own reader would skip them.
let skip: Set<String> = ["com.1password.1password", "com.agilebits.onepassword7", "com.apple.keychainaccess", "com.apple.Passwords", "com.bitwarden.desktop"]
for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !skip.contains(app.bundleIdentifier ?? "") {
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.25)
    guard let win = attr(ax, kAXFocusedWindowAttribute) ?? (attr(ax, kAXWindowsAttribute) as? [AXUIElement])?.first as CFTypeRef? else { continue }
    var c = Count(); let t = Date()
    walk(win as! AXUIElement, &c, depth: 0, deadline: t.addingTimeInterval(3))
    print(String(format: "%-28@ elements %5d  with frame %5d  with text %5d  depth %3d  %6.0f ms", (app.localizedName ?? "?") as NSString, c.all, c.framed, c.labelled, c.depth, Date().timeIntervalSince(t) * 1000))
}
