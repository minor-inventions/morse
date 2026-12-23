import AppKit
import ApplicationServices

/// A user-initiated mailbox selection. No planner, message search, key events or button presses.
public enum MailSent {
    @MainActor public static func open() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { app, _ in
            guard let app, app.bundleIdentifier == "com.apple.mail" else { return }
            let pid = app.processIdentifier
            Task.detached { await selectSent(pid: pid) }
        }
    }

    static func preferred(_ labels: [String]) -> Int? {
        guard labels.contains("Inbox") || labels.contains("All Inboxes") else { return nil }
        for name in ["All Sent", "Sent"] {
            let matches = labels.indices.filter { labels[$0] == name }
            if !matches.isEmpty { return matches.count == 1 ? matches[0] : nil }
        }
        return nil
    }

    private static func selectSent(pid: pid_t) async {
        guard let window = ScreenReader.focusedWindow(pid: pid) else { return }
        var pending = [window]
        let deadline = ContinuousClock.now + .seconds(1)
        while let node = pending.popLast(), ContinuousClock.now < deadline {
            guard let kind = ScreenReader.kind(of: node), !kind.secure else { continue }
            switch kind.role {
            case "AXWindow", "AXGroup", "AXSplitGroup", "AXScrollArea":
                pending.append(contentsOf: ScreenReader.children(of: node).reversed())
            case "AXOutline":
                let rows = ScreenReader.children(of: node).prefix(60).filter {
                    ScreenReader.kind(of: $0)?.role == "AXRow"
                }
                var labels: [String] = []
                for row in rows {
                    guard ContinuousClock.now < deadline else { return }
                    let names = ScreenReader.children(of: row).filter {
                        ScreenReader.kind(of: $0)?.role == "AXCell"
                    }.flatMap { ScreenReader.children(of: $0) }.compactMap { child -> String? in
                        guard ScreenReader.kind(of: child)?.role == "AXStaticText" else { return nil }
                        return ScreenReader.string(child, kAXValueAttribute)
                    }
                    labels.append(names.first ?? "")
                }
                guard let index = preferred(labels), await FrontApp.current()?.pid == pid,
                    let current = ScreenReader.focusedWindow(pid: pid), CFEqual(current, window)
                else { return }
                AXUIElementSetAttributeValue(rows[index], kAXSelectedAttribute as CFString, kCFBooleanTrue)
                return
            default: continue
            }
        }
    }
}
