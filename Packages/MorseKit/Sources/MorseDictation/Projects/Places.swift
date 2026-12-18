import MorseContext
import MorseSpeech

extension Place {
    /// What kind of place `app` is, from its bundle ID alone. Apps Morse
    /// doesn't know, and no app at all, are prose: rules stay off when in doubt.
    public init(_ app: FrontApp?) {
        guard let id = app?.bundleID else {
            self = .prose
            return
        }
        if Self.terminals.contains(id) {
            self = .terminal
        } else if Self.editors.contains(id) || Self.editorFamilies.contains(where: id.hasPrefix) {
            self = .codeEditor
        } else if Self.chats.contains(id) {
            self = .aiChat
        } else {
            self = .prose
        }
    }

    /// Claude Code runs in these, so they're also where Morse looks for a project.
    static let terminals: Set<String> = [
        "com.apple.Terminal", "com.mitchellh.ghostty", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
        "dev.warp.Warp-Preview", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm",
    ]

    static let editors: Set<String> = [
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium",
        "com.todesktop.230313mzl4w4u92",  // Cursor
        "com.exafunction.windsurf", "dev.zed.Zed", "dev.zed.Zed-Preview", "com.apple.dt.Xcode",
        "com.google.android.studio", "com.sublimetext.4", "com.sublimetext.3", "com.panic.Nova",
        "com.barebones.bbedit", "com.t3tools.t3code",
    ]

    /// IntelliJ, PyCharm, WebStorm, GoLand and the rest.
    static let editorFamilies = ["com.jetbrains."]

    /// ChatGPT.app reports `com.openai.codex` since late 2026 (Codex.app shares it);
    /// `com.openai.chat` is older installs.
    static let chats: Set<String> = ["com.anthropic.claudefordesktop", "com.openai.chat", "com.openai.codex"]
}
