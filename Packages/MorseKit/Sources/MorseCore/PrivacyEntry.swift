import Foundation

/// A System Settings privacy list Morse asks to be in by hand: macOS has no dialog that
/// adds it already switched on.
public enum PrivacyList: String, Sendable, CaseIterable {
    /// Pasting, and hearing a lone modifier key.
    case accessibility = "Accessibility"
    /// Control's pictures and the assistant's.
    case screenRecording = "ScreenCapture"
}

/// Morse's own row in a privacy list.
///
/// macOS remembers which signature each row was switched on for. A Morse signed differently
/// (a `just install` build, then the downloaded one, with the same bundle id) finds the row
/// on but not its own: macOS keeps saying no, and switching it off and on again changes
/// nothing. Forgetting the row and asking again puts back one that matches this build.
public enum PrivacyEntry {
    public typealias Runner = (_ tool: URL, _ arguments: [String]) -> Int32

    /// Forgets this app's own row in `list`. False if it couldn't, or there's no bundle id:
    /// `tccutil reset Accessibility` without one would clear every app's switch.
    /// Needs no password: an app may clear its own rows.
    @discardableResult
    public static func forget(_ list: PrivacyList, bundleID: String?, run: Runner = tccutil) -> Bool {
        guard let id = bundleID?.trimmingCharacters(in: .whitespaces), !id.isEmpty else { return false }
        return run(URL(fileURLWithPath: "/usr/bin/tccutil"), ["reset", list.rawValue, id]) == 0
    }

    /// Whether macOS is running this app from a copy in a random folder, as it does with an
    /// app opened from a download without moving it first. Rows added there don't last.
    public static func isTranslocated(_ bundlePath: String) -> Bool {
        bundlePath.contains("/AppTranslocation/")
    }

    /// Runs `tccutil`, waiting for it. Its output says only that it reset.
    public static func tccutil(_ tool: URL, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return -1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
