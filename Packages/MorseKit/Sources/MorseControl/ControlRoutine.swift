import Foundation

/// Only explicit commands can start familiar, reversible operations immediately.
extension ControlStep {
    func routine(in app: String) -> Bool {
        let sensitiveApps = [
            "terminal", "iterm", "ghostty", "warp", "console", "keychain", "password",
            "settings", "preferences", "wallet", "authenticator", "script editor", "automator",
        ]
        if sensitiveApps.contains(where: { app.localizedCaseInsensitiveContains($0) }) { return false }
        if let target, target.handOff || target.name.isEmpty || target.name.count > 80 { return false }
        switch self {
        case .gesture, .window, .open, .focus, .scroll: return true
        case .menu, .show: return false
        case .key(let key):
            switch key {
            case .undo, .redo, .selectAll: return false
            default: return true
            }
        case .type(let field, let contents):
            return field.focused && field.selection?.length == 0 && contents.count <= 160
                && ControlPolicy.printable(contents)
        case .set(let item, _): return item.checked != nil
        case .press(let item):
            if item.role == .tab || item.role == .menu { return true }
            let ordinary: Set<String> = [
                "bold", "italic", "underline", "strikethrough", "search", "find", "filter", "sort",
                "next", "previous", "back", "forward", "zoom in", "zoom out", "show sidebar",
                "hide sidebar", "expand", "collapse", "play", "pause", "refresh", "reload", "today",
                "list view", "grid view", "preview", "show more", "details", "show details",
            ]
            return ordinary.contains(ControlCommand.normalize(item.name))
        }
    }
}
