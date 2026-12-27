import AppKit
import MorseContext

extension MacExecutor: DraftDestination {
    /// Only native composers with a complete, unambiguous set of fields qualify. In particular,
    /// a web page's labels, a screenshot or the planner's reconstruction cannot establish identity.
    func draft(for command: AgentCommand, on sight: Sight) async -> SendReview.Draft? {
        guard reachesBehind, let pid = sight.pid, !sight.partial, let handles = sight.handles, handles.pid == pid,
            let window = windows.front(of: pid), !window.isPrivate, window.bounds == sight.windowFrame,
            !prompted(), !(await MacObserver.passwordInFront()),
            let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
            ["com.apple.mail", "com.apple.MobileSMS", "com.apple.iChat"].contains(bundle),
            let button = Self.sendButton(for: command, on: sight),
            (try? await shows(button.number, on: sight)) == true,
            let element = handles.element(button.number),
            let original = ScreenReader.element(element, kAXWindowAttribute),
            let focused = ScreenReader.focusedWindow(pid: pid), CFEqual(original, focused)
        else { return nil }
        let fresh = AppControls.Handles()
        let look = AppControls.look(pid: pid, into: fresh)
        guard !look.partial, !look.controls.contains(where: \.secure),
            look.controls.filter({ SafetyGate.sends($0.label ?? "") }) == [button],
            let current = fresh.element(button.number), CFEqual(current, element)
        else { return nil }
        func field(_ names: [String], requireFocus: Bool = false) -> String? {
            let matches = look.controls.filter {
                let label = ($0.label ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ": "))
                return names.contains(label)
            }
            guard matches.count == 1, let field = matches.first,
                ["text field", "text area", "combo box", "pop-up button"].contains(field.role),
                let control = fresh.element(field.number), let old = handles.element(field.number),
                CFEqual(old, control), let kind = ScreenReader.kind(of: control), !kind.secure,
                kind.role == AppControls.role(named: field.role),
                let raw = AccessibilityCalls().value(control, kAXValueAttribute) as? String,
                !raw.contains("\u{fffc}"), !raw.contains("…")
            else { return nil }
            if requireFocus {
                let app = AXUIElementCreateApplication(pid)
                guard let focus = ScreenReader.element(app, kAXFocusedUIElementAttribute), CFEqual(focus, control)
                else { return nil }
            }
            return raw
        }
        let requireFocus: Bool
        if case .press = command { requireFocus = true } else { requireFocus = false }
        let mail = bundle == "com.apple.mail"
        guard let account = field(["from", "account"]), !account.isEmpty,
            let to = field(["to", "recipients"]), !to.isEmpty,
            let body = field(["message", "message body", "body"], requireFocus: requireFocus),
            !body.allSatisfy(\.isWhitespace),
            let attachments = field(["attachments"]), ["0", "none"].contains(attachments.lowercased())
        else { return nil }
        var recipients = to
        let subject = mail ? field(["subject"]) : nil
        if mail {
            guard subject != nil, let cc = field(["cc"]), let bcc = field(["bcc"]),
                account.contains("@"), to.contains("@")
            else { return nil }
            if !cc.isEmpty { recipients += "\nCc  " + cc }
            if !bcc.isEmpty { recipients += "\nBcc  " + bcc }
        }
        return .init(
            app: mail ? "Mail" : "Messages", account: account, recipients: recipients,
            subject: subject, body: body, attachments: attachments, window: window, button: button)
    }

    static func sendButton(for command: AgentCommand, on sight: Sight) -> AppControl? {
        let candidates = sight.controls.filter { SafetyGate.sends($0.label ?? "") }
        guard candidates.count == 1, let button = candidates.first, button.role == "button",
            ["send", "send message"].contains(button.label?.lowercased() ?? "")
        else { return nil }
        switch command {
        case .pressControl(let number) where number == button.number: return button
        case .click(let pixel, .left, 1):
            guard let point = sight.geometry?.point(pixel), button.frame.contains(point) else { return nil }
            return button
        case .press(let chord) where ["return", "cmd+return", "ctrl+return", "cmd+shift+d"].contains(chord.written):
            return button
        default: return nil
        }
    }

    func submit(_ draft: SendReview.Draft, on sight: Sight) throws -> SendResult {
        let number = draft.button.number
        guard !prompted(), windows.front(of: draft.window.pid) == draft.window,
            let handles = sight.handles, handles.isEnabled(number) == true, let button = handles.element(number),
            let focused = ScreenReader.focusedWindow(pid: draft.window.pid),
            let original = ScreenReader.element(button, kAXWindowAttribute), CFEqual(original, focused),
            AppControls.label(of: button) == draft.button.label,
            ScreenReader.frame(of: button) == draft.button.frame
        else { return .changed }
        try Task.checkCancellation()
        LiveTrace.current?.delivery("attempt")
        switch Delivery(AXUIElementPerformAction(button, kAXPressAction as CFString)) {
        case .refused: return .manual
        case .delivered, .uncertain: return .unknown  // AX acknowledges input, not delivery.
        }
    }
}
