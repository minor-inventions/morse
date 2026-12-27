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
    do { try process.run() } catch {
        print("Couldn't launch open. Stopping.")
        exit(1)
    }
    process.waitUntilExit()
    guard process.terminationReason == .exit, process.terminationStatus == 0 else {
        print("Couldn't open the test target. Stopping.")
        exit(1)
    }
}

/// TextEdit by default, with an empty document of our own (`page`). With --app, whatever
/// field has focus in that app (after --open, if given), so a tester can click into a
/// Slack draft or a Notes page first and point the test at it.
final class Target {
    let name: String
    let app: NSRunningApplication
    let ui: AXUIElement
    let ownPage: Bool
    private let opened: URL?
    let page: URL
    private(set) var area: AXUIElement!
    private(set) var isSecure = false
    private var before = ""

    init(name: String, open: String?, page: URL) {
        self.name = name
        ownPage = name == "TextEdit" && open == nil
        opened = open.map { URL(fileURLWithPath: $0) }
        self.page = page
        if ownPage {
            // A new file each run: rewriting one TextEdit still has open (a run that was killed
            // before closing it) made TextEdit beep at every ⌘V after its next autosave. Never
            // write under an open window, even if a process number comes round again.
            let textEdit = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first
            let windows = textEdit.flatMap {
                attribute(AXUIElementCreateApplication($0.processIdentifier), kAXWindowsAttribute) as? [AXUIElement]
            }
            if windows?.contains(where: { Self.shows(page, $0) }) == true {
                print("TextEdit already has \(page.lastPathComponent) open. Close it without saving, then run again.")
                exit(1)
            }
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

    /// Whether `window` is this run's page: TextEdit titles it with the file name, with or
    /// without ".txt".
    func isPage(_ window: AXUIElement) -> Bool { Self.shows(page, window) }

    private static func shows(_ page: URL, _ window: AXUIElement) -> Bool {
        let title = attribute(window, kAXTitleAttribute) as? String
        return title == page.deletingPathExtension().lastPathComponent || title == page.lastPathComponent
    }

    /// The text area of our TextEdit document, or the focused field of the target app.
    private func field() -> AXUIElement? {
        if let opened { return pageField(opened) }
        if !ownPage {
            guard let focused = attribute(ui, kAXFocusedUIElementAttribute),
                CFGetTypeID(focused) == AXUIElementGetTypeID()
            else { return nil }
            let element = focused as! AXUIElement  // Checked by type ID above.
            let role = attribute(element, kAXRoleAttribute) as? String
            return role == kAXTextAreaRole || role == kAXTextFieldRole ? element : nil
        }
        guard let windows = attribute(ui, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        let ours = windows.first { isPage($0) }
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

    private func pageField(_ file: URL) -> AXUIElement? {
        guard let window = attribute(ui, kAXFocusedWindowAttribute).map({ $0 as! AXUIElement }) else { return nil }
        return openedField(
            in: window, file: file,
            role: { attribute($0, kAXRoleAttribute) as? String },
            location: { node in
                let value = attribute(node, CFEqual(node, window) ? kAXDocumentAttribute : kAXURLAttribute)
                if let url = value as? URL { return url }
                return (value as? String).flatMap { URL(string: $0) }
            },
            children: { attribute($0, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
        )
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

    /// Empties the field if the app lets us, and brings the target forward. If macOS won't
    /// (someone is using the Mac), stop: the paste would land in their app.
    func clear() {
        var problem: String?
        for _ in 0..<3 {
            bringForward()
            pause(ms: 300)
            problem = frontProblem()
            if problem == nil {
                AXUIElementSetAttributeValue(area, kAXValueAttribute as CFString, "" as CFString)
                before = text()
                return
            }
        }
        print("\(problem ?? "\(name) isn't in front"), so the paste would land somewhere else. Stopping.")
        exit(1)
    }

    /// The app in front, its window raised and made main, the field focused. `activate()` alone
    /// can be ignored from a background process (macOS 14+), and a window can show in front
    /// while another app, even loginwindow, takes the keys.
    private func bringForward() {
        AXUIElementSetAttributeValue(ui, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        app.activate()
        if let window = window() {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        AXUIElementSetAttributeValue(area, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    private func window() -> AXUIElement? {
        attribute(area, kAXWindowAttribute).map { $0 as! AXUIElement }  // AXWindow is an element.
    }

    /// Why a ⌘V wouldn't reach the field, asked fresh of macOS each time (`NSWorkspace` in a tool
    /// with no run loop can answer from before), or nil when it would. On the MacBook Pro on
    /// 2026-12-17, TextEdit showed in front for hours while Morse's ⌘V went unanswered.
    func frontProblem() -> String? {
        var pid: pid_t = 0
        let focused = attribute(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute)
        if let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() {
            AXUIElementGetPid(focused as! AXUIElement, &pid)  // Checked by type ID above.
        }
        guard pid == app.processIdentifier else {
            let front = NSRunningApplication(processIdentifier: pid)
            let to = pid == 0 ? "no app" : front?.bundleIdentifier ?? "process \(pid)"
            return "\(name) isn't in front (keys go to \(to))"
        }
        let key = attribute(ui, kAXFocusedWindowAttribute)
        guard let key, let window = window(), CFEqual(key, window) else {
            let title = key.flatMap { attribute($0 as! AXUIElement, kAXTitleAttribute) as? String }
            return "\(name)'s key window is \(title.map { "“\($0)”" } ?? "none"), not the test's"
        }
        if let opened {
            guard let field = pageField(opened), CFEqual(field, area) else {
                return "\(name) isn't showing the requested test field"
            }
        }
        guard let focusedField = attribute(ui, kAXFocusedUIElementAttribute), CFEqual(focusedField, area),
            attribute(area, kAXFocusedAttribute) as? Bool == true
        else {
            return "\(name)'s text field doesn't have focus"
        }
        return nil
    }

}
