// The app `just live-test` dictates into, and how it reads what landed there.
import AppKit
import ApplicationServices
import Foundation

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

private func pause(ms: Int) { usleep(useconds_t(max(0, ms) * 1000)) }

private func run(_ path: String, _ args: [String]) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    try? process.run()
    process.waitUntilExit()
}

/// TextEdit by default, with an empty document of our own (`page`). With --app, whatever
/// field has focus in that app (after --open, if given), so a tester can click into a
/// Slack draft or a Notes page first and point the test at it.
final class Target {
    let name: String
    let app: NSRunningApplication
    let ui: AXUIElement
    let ownPage: Bool
    let opened: Bool
    private(set) var area: AXUIElement!
    private(set) var isSecure = false
    private var before = ""

    init(name: String, open: String?, page: URL) {
        self.name = name
        ownPage = name == "TextEdit" && open == nil
        opened = open != nil
        if ownPage {
            try? "".write(to: page, atomically: true, encoding: .utf8)
            run("/usr/bin/open", ["-a", "TextEdit", page.path])
        } else {
            run("/usr/bin/open", ["-a", name] + (open.map { [$0] } ?? []))
        }
        pause(ms: 2500)
        guard let front = NSWorkspace.shared.frontmostApplication,
            front.localizedName == name || front.bundleIdentifier == name
        else {
            print("\(name) isn't in front after opening it. Is it installed? Stopping.")
            exit(1)
        }
        app = front
        ui = AXUIElementCreateApplication(front.processIdentifier)
        // Chrome and Electron apps (Slack, Notion, VS Code, Claude) only build their
        // accessibility tree when asked, and a moment after; without it the field can't be read.
        AXUIElementSetAttributeValue(ui, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(ui, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        pause(ms: 500)
        var found = field()
        for _ in 0..<4 where found == nil {
            pause(ms: 1000)
            found = field()
        }
        guard let found else {
            print("Couldn't find a text field in \(name). Click into one, then run this again.")
            exit(1)
        }
        area = found
        isSecure = attribute(found, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole
    }

    /// The text area of our TextEdit document, or the focused field of the target app.
    private func field() -> AXUIElement? {
        if opened, let page = pageField() { return page }
        if !ownPage {
            guard let focused = attribute(ui, kAXFocusedUIElementAttribute),
                CFGetTypeID(focused) == AXUIElementGetTypeID()
            else { return nil }
            let element = focused as! AXUIElement  // Checked by type ID above.
            let role = attribute(element, kAXRoleAttribute) as? String
            return role == kAXTextAreaRole || role == kAXTextFieldRole ? element : pageField()
        }
        guard let windows = attribute(ui, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        let ours = windows.first { (attribute($0, kAXTitleAttribute) as? String)?.hasPrefix("landed") == true }
        func find(_ element: AXUIElement, depth: Int) -> AXUIElement? {
            if attribute(element, kAXRoleAttribute) as? String == kAXTextAreaRole { return element }
            guard depth < 6, let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] else {
                return nil
            }
            for child in children { if let found = find(child, depth: depth + 1) { return found } }
            return nil
        }
        return ours.flatMap { find($0, depth: 0) }
    }

    /// With --open, or when nothing with text has focus: the first text box in the front
    /// window, focused. Browsers leave focus in the address bar when they open a file,
    /// whatever the page asks; Notes leaves it in the list of notes.
    private func pageField() -> AXUIElement? {
        guard let window = attribute(ui, kAXFocusedWindowAttribute).map({ $0 as! AXUIElement }) else { return nil }
        func find(_ element: AXUIElement, inPage: Bool, depth: Int) -> AXUIElement? {
            let role = attribute(element, kAXRoleAttribute) as? String
            // A text area anywhere (Notes' page); a one-line field only inside a web page,
            // never a search box or the address bar.
            if role == kAXTextAreaRole || (inPage && role == kAXTextFieldRole) { return element }
            guard depth < 30, let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] else {
                return nil
            }
            for child in children {
                if let found = find(child, inPage: inPage || role == "AXWebArea", depth: depth + 1) { return found }
            }
            return nil
        }
        guard let found = find(window, inPage: false, depth: 0) else { return nil }
        AXUIElementSetAttributeValue(found, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        return found
    }

    /// What's in the field. A password field hides its value, so its length stands in.
    func text() -> String {
        if isSecure { return String(repeating: "•", count: attribute(area, kAXNumberOfCharactersAttribute) as? Int ?? 0) }
        return attribute(area, kAXValueAttribute) as? String ?? ""
    }

    /// What this run added to the field: all of it once it's been emptied, else what's new.
    func landed() -> String {
        let now = text()
        if now == before { return "" }
        if !before.isEmpty, let range = now.range(of: before) {
            return String(now[..<range.lowerBound]) + String(now[range.upperBound...])
        }
        return now
    }

    /// Empties the field if the app lets us, and makes sure the target is in front. If macOS
    /// won't bring it forward (someone is using the Mac), stop: the paste would land in their app.
    func clear() {
        AXUIElementSetAttributeValue(area, kAXValueAttribute as CFString, "" as CFString)
        for _ in 0..<3 {
            app.activate()
            AXUIElementSetAttributeValue(area, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            pause(ms: 300)
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier {
                before = text()
                return
            }
        }
        print("\(name) isn't in front, so the paste would land somewhere else. Stopping. Run it when the Mac is free.")
        exit(1)
    }

    /// Presses the paste-last key (⌥⇧V) into the emptied field: milliseconds until the
    /// last dictation landed again, or nil.
    func pasteLast() -> Int? {
        clear()
        let pressed = Date()
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: 9, keyDown: down)
            event?.flags = [.maskAlternate, .maskShift]
            event?.post(tap: .cghidEventTap)
        }
        while Date().timeIntervalSince(pressed) < 2 {
            if !landed().isEmpty { return Int(Date().timeIntervalSince(pressed) * 1000) }
            usleep(1000)
        }
        return nil
    }
}
