/// When the assistant may look at the screen and send a question at all.
///
/// Pure, so each rule is a test. The app reads the facts at key-down or wake, as it does
/// for dictation.
public enum ScreenPrivacy {
    public enum Verdict: Sendable, Equatable {
        /// Look, and send the question with what was seen.
        case look
        /// A password is in front: send nothing, not even the question, and say so.
        case privateScreen
    }

    /// Password managers: never looked at, even with no password field focused, since the
    /// whole window is secrets.
    public static let passwordManagers: Set<String> = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword-osx",
        "com.bitwarden.desktop", "com.apple.keychainaccess", "com.apple.Passwords", "org.keepassxc.keepassxc",
        "com.dashlane.dashlanephonefinal", "com.lastpass.LastPass", "in.sinew.Enpass-Desktop",
        "com.proton.pass.electron",
    ]

    /// Morse and its helpers: their windows show what the user said, so the agent never
    /// reads or captures them.
    public static func isMorse(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return bundleID == "fyi.savi.morse" || bundleID.hasPrefix("fyi.savi.morse.")
    }

    /// `secureInput`: the front app holds secure input (`SecureInput.isSecret`).
    /// `passwordField`: the focused field is a password field (`FocusedField.isPassword`).
    public static func verdict(front: FrontApp?, secureInput: Bool, passwordField: Bool) -> Verdict {
        if secureInput || passwordField { return .privateScreen }
        if let id = front?.bundleID, passwordManagers.contains(id) { return .privateScreen }
        return .look
    }
}
