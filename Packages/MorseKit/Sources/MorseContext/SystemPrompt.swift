import AppKit
import CoreGraphics

/// macOS's own prompts: a password, a permission, opening a downloaded app, logging out. They
/// come from system processes, over whatever app they're about, and are the user's to answer.
public enum SystemPrompt {
    /// The processes that show them, by bundle ID.
    static let owners: Set<String> = [
        "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent",
        "com.apple.tcc.AuthorizationPromptService", "com.apple.accessibility.universalAccessAuthWarn",
        "com.apple.UserNotificationCenter", "com.apple.coreservices.uiagent", "com.apple.loginwindow",
        // Location, file server passwords, AirPlay codes.
        "com.apple.CoreLocationAgent", "com.apple.NetAuthAgent", "com.apple.AirPlayUIAgent",
    ]

    /// Whether one is on screen now.
    public static func isShowing() -> Bool {
        let list =
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return isShowing(in: list) { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
    }

    static func isShowing(in list: [[String: Any]], bundleID: (Int32) -> String?) -> Bool {
        list.contains { info in
            guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                let bounds = info[kCGWindowBounds as String] as? [String: Any],
                let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                // These processes can keep a clear or tiny helper window up with nothing to answer.
                rect.width >= 100, rect.height >= 60, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0
            else { return false }
            return bundleID(pid).map(owners.contains) ?? false
        }
    }
}
