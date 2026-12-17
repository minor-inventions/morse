// What `just live-test` checks before the runs, and tidies after.
import AppKit
import Carbon
import Foundation

/// The app holding macOS secure input (a focused password field, or Terminal's Secure
/// Keyboard Entry), if any. While it's on, Morse sends nothing to cleanup.
func secureInputHolder() -> String? {
    guard IsSecureEventInputEnabled() else { return nil }
    let ioreg = Process()
    let pipe = Pipe()
    ioreg.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
    ioreg.arguments = ["-l", "-w", "0", "-d", "1"]
    ioreg.standardOutput = pipe
    try? ioreg.run()
    let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    ioreg.waitUntilExit()
    let pid = out.components(separatedBy: "\"kCGSSessionSecureInputPID\"=").dropFirst().first
        .flatMap { Int32($0.prefix { $0.isNumber }) }
    let name = pid.flatMap { NSRunningApplication(processIdentifier: $0)?.localizedName }
    return name ?? pid.map { "process \($0)" } ?? "an unknown app"
}

/// When nothing landed: whether keys went to the field, which modifiers the keyboard state holds
/// (⌥⌘V is a different command and only beeps), and what Morse's ⌘V carried. On the MacBook Pro
/// on 2026-12-17, TextEdit beeped at Morse's ⌘V for hours and the cause was gone before it could
/// be read; this reads it next time.
func missNote(since: Date) -> String {
    let flags = CGEventSource.flagsState(.hidSystemState)
    let names: [(CGEventFlags, String)] = [
        (.maskCommand, "⌘"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskControl, "⌃"), (.maskSecondaryFn, "fn"),
    ]
    let held = names.filter { flags.contains($0.0) }.map(\.1).joined()
    let front = target.frontProblem() ?? "\(target.name) in front with the field focused"
    let sent = morseLog(containing: "pressed ⌘V", since: since).last ?? "Morse sent no ⌘V"
    return "  (\(front); modifiers held: \(held.isEmpty ? "none" : held); \(sent))"
}

/// Closes TextEdit's window for this run's page without saving, so no "Save?" sheet is left
/// behind, and deletes the file. Any other TextEdit window is left alone.
func closeOwnPage(_ target: Target) {
    guard target.ownPage, let windows = attribute(target.ui, kAXWindowsAttribute) as? [AXUIElement] else { return }
    for window in windows where target.isPage(window) {
        guard let close = attribute(window, kAXCloseButtonAttribute) else { continue }
        AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString)
        usleep(600_000)
        // The "Do you want to keep this document?" sheet: press its Delete / Don't Save button.
        let sheets = (attribute(window, kAXChildrenAttribute) as? [AXUIElement] ?? [])
            .filter { attribute($0, kAXRoleAttribute) as? String == "AXSheet" }
        for sheet in sheets {
            let buttons = (attribute(sheet, kAXChildrenAttribute) as? [AXUIElement] ?? [])
                .filter { attribute($0, kAXRoleAttribute) as? String == kAXButtonRole }
            let discard = buttons.first {
                let title = (attribute($0, kAXTitleAttribute) as? String ?? "").lowercased()
                return title.hasPrefix("don") || title == "delete" || title.hasPrefix("revert")
            }
            if let discard { AXUIElementPerformAction(discard, kAXPressAction as CFString) }
        }
    }
    try? FileManager.default.removeItem(at: target.page)
}
