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

/// Waits for Morse's "ready to dictate: 1840 ms after launch, model opened in 1200 ms" and returns
/// both numbers. The first launch of a new build can spend minutes compiling the speech model for
/// the Neural Engine (110 s on the MacBook Pro on 2026-12-17); every take before it ends would
/// miss. If it hasn't ended in 4 minutes, quit Morse and stop rather than report misses.
func waitUntilReady(since launched: Date, process: String) -> (coldStart: Int?, modelOpen: Int?) {
    while Date().timeIntervalSince(launched) < 240 {
        sleep(ms: 1000)
        if let line = morseLog(containing: "ready to dictate", since: launched).last {
            let opened = line.components(separatedBy: "opened in").last ?? ""
            return (number(before: " ms after launch", in: line), number(before: " ms", in: opened))
        }
    }
    print("Morse's model is still opening after 4 minutes, so it can't take a dictation yet. Stopping; run again.")
    quit(process)
    exit(1)
}

/// When nothing landed: what was in front and which modifiers the keyboard state holds, since
/// a ⌘V that arrives with another modifier (⌥⌘V) is a different command and only beeps. On the
/// MacBook Pro on 2026-12-17, TextEdit beeped at Morse's ⌘V for over an hour and the cause was
/// gone before it could be read; this reads it next time, with what Morse's ⌘V carried.
func missNote(since: Date) -> String {
    let flags = CGEventSource.flagsState(.hidSystemState)
    let names: [(CGEventFlags, String)] = [
        (.maskCommand, "⌘"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskControl, "⌃"), (.maskSecondaryFn, "fn"),
    ]
    let held = names.filter { flags.contains($0.0) }.map(\.1).joined()
    let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing"
    let sent = morseLog(containing: "pressed ⌘V", since: since).last ?? "Morse sent no ⌘V"
    return "  (\(front) in front; modifiers held: \(held.isEmpty ? "none" : held); \(sent))"
}

/// Closes TextEdit's window for our own page without saving, so no "Save?" sheet is left
/// behind. Any other TextEdit window is left alone.
func closeOwnPage(_ target: Target) {
    guard target.ownPage, let windows = attribute(target.ui, kAXWindowsAttribute) as? [AXUIElement] else { return }
    for window in windows where (attribute(window, kAXTitleAttribute) as? String)?.hasPrefix("landed") == true {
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
}
