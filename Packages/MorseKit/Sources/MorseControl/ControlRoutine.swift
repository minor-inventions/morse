import Foundation

public enum ControlMode: Equatable, Sendable {
    case routine, review
}

/// User commands can start familiar, reversible operations immediately. A
/// suggestion from a model has less authority than an explicit instruction.
extension ControlStep {
    func routine(in app: String, requested text: String, suggested: Bool) -> Bool {
        let sensitiveApps = [
            "terminal", "iterm", "ghostty", "warp", "console", "keychain", "password",
            "settings", "preferences", "wallet", "authenticator", "script editor", "automator",
        ]
        if sensitiveApps.contains(where: { app.localizedCaseInsensitiveContains($0) }) { return false }
        if let target, target.handOff || target.name.isEmpty || target.name.count > 80 { return false }
        let request = ControlCommand.normalize(text)
        switch self {
        case .gesture(let kind, _, _):
            switch kind {
            case .hover, .scroll: return true
            case .choose, .rightClick, .doubleClick, .drag: return !suggested
            }
        case .window: return !suggested
        case .menu: return false
        case .show: return false
        case .open: return !suggested
        case .focus, .scroll: return true
        case .key(let key):
            switch key {
            case .undo, .redo, .selectAll: return false
            default: return true
            }
        case .type(let field, let contents):
            return field.focused && field.selection?.length == 0 && contents.count <= 160
                && !suggested && ControlPolicy.printable(contents)
        case .set(let item, _):
            guard item.checked != nil else { return false }
            // A model must not turn on an unrelated setting to solve a vague request.
            return !suggested || request.contains(ControlCommand.normalize(item.name))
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
