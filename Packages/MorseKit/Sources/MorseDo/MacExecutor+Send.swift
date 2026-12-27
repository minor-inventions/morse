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
        guard !look.partial else { return nil }
        return Self.readDraft(
            for: command, bundle: bundle, window: window, button: button,
            controls: look.controls, handles: handles, fresh: fresh, calls: AccessibilityCalls())
    }

    static func readDraft(
        for command: AgentCommand, bundle: String, window: CuaWindowRef, button: AppControl,
        controls: [AppControl], handles: AppControls.Handles, fresh: AppControls.Handles, calls: AccessibilityCalls
    ) -> SendReview.Draft? {
        guard !controls.contains(where: \.secure), let element = handles.element(button.number),
            controls.filter({ SafetyGate.sends($0.label ?? "") }) == [button],
            let current = fresh.element(button.number), CFEqual(current, element)
        else { return nil }
        func field(_ names: [String], requireFocus: Bool = false) -> String? {
            let matches = controls.filter {
                let label = ($0.label ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ": "))
                return names.contains(label)
            }
            guard matches.count == 1, let field = matches.first,
                ["text field", "text area", "combo box", "pop-up button"].contains(field.role),
                let control = fresh.element(field.number), let old = handles.element(field.number),
                CFEqual(old, control), let kind = calls.kind(control), !kind.secure,
                kind.role == AppControls.role(named: field.role),
                let raw = calls.value(control, kAXValueAttribute) as? String,
                !raw.contains("\u{fffc}"), !raw.contains("…")
            else { return nil }
            if requireFocus, calls.focused(control) != true { return nil }
            return raw
        }
        let requireFocus: Bool
        if case .press = command { requireFocus = true } else { requireFocus = false }
        let mail = bundle == "com.apple.mail"
        // A display name is not an identity. Accept only fully resolved, visible addresses.
        func address(_ value: String) -> Bool {
            if !mail, value.wholeMatch(of: #/\+[1-9][0-9]{6,14}/#) != nil { return true }
            return value.wholeMatch(of: #/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/#) != nil
        }
        func resolved(_ value: String) -> Bool {
            value.components(separatedBy: ",").allSatisfy { address($0.trimmingCharacters(in: .whitespaces)) }
        }
        guard let account = field(["from", "account"]), address(account),
            let to = field(["to", "recipients"]), resolved(to),
            let body = field(["message", "message body", "body"], requireFocus: requireFocus),
            !body.allSatisfy(\.isWhitespace),
            let attachments = field(["attachments"]), ["0", "none"].contains(attachments.lowercased())
        else { return nil }
        let subject = mail ? field(["subject"]) : nil
        let cc = mail ? field(["cc"]) : ""
        let bcc = mail ? field(["bcc"]) : ""
        guard !mail || subject != nil, let cc, let bcc,
            cc.isEmpty || resolved(cc), bcc.isEmpty || resolved(bcc)
        else { return nil }
        return .init(
            app: mail ? "Mail" : "Messages", account: account, recipients: to, cc: cc, bcc: bcc,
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
        return try Self.pressSend(button, draft: draft, calls: AccessibilityCalls())
    }

    static func pressSend(_ button: AXUIElement, draft: SendReview.Draft, calls: AccessibilityCalls) throws
        -> SendResult
    {
        try Task.checkCancellation()
        guard RunReplies.current?.claimAttempt(app: draft.app) != false else { throw CancellationError() }
        LiveTrace.current?.delivery("attempt")
        switch Delivery(calls.perform(button, kAXPressAction)) {
        case .refused: return .manual
        case .delivered, .uncertain: return .unknown  // AX acknowledges input, not delivery.
        }
    }
}
