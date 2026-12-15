import AppKit
import MorseContext

@MainActor enum ControlDelivery {
    static func execute(
        _ step: ControlStep, at address: CuaWindow, driver: CuaConnection, image: CuaImage?,
        window: AXUIElement?, element: AXUIElement?, active: () -> Bool
    ) async throws -> ControlReceipt {
        guard let window, address.valid() else { throw ControlIssue.changed }
        // Avoid clicking a field that already has focus. Some apps would
        // move the caret or select the whole line on a second click.
        if case .focus(let target) = step, target.focused {
            guard let element, ControlNodes.isFocused(element, pid: address.pid) else { throw ControlIssue.changed }
            return .init("Focused \(target.name)", verified: true)
        }
        let before: ControlNodes.PressState
        if case .press = step, let element {
            before = ControlNodes.pressState(element)
        } else {
            before = .unknown
        }
        let layout: CGRect?
        if case .window(let position) = step {
            guard let visible = visibleFrame(containing: address.frame) else { throw ControlIssue.unavailable }
            layout = position.frame(in: visible)
        } else {
            layout = nil
        }
        try await driver.perform(step, at: address, image: image, layout: layout)
        try Task.checkCancellation()

        // An input receipt says only that Cua delivered the request. Read
        // back this control in this window, without ever resending input.
        func confirm(_ message: String, otherwise warning: String, when observed: () -> Bool) async throws
            -> ControlReceipt
        {
            for attempt in 0..<6 {
                guard active() else { break }
                if observed() { return .init(message, verified: true) }
                if attempt < 5 { try await Task.sleep(for: .milliseconds(60)) }
            }
            return .init(warning, verified: false)
        }

        switch step {
        case .window:
            for attempt in 0..<6 {
                guard active() else { throw ControlIssue.changed }
                if let actual = ScreenReader.frame(of: window), let layout,
                    abs(actual.minX - layout.minX) <= 2, abs(actual.minY - layout.minY) <= 2,
                    abs(actual.width - layout.width) <= 2, abs(actual.height - layout.height) <= 2
                {
                    return .init(arrangedFrame: actual)
                }
                if attempt < 5 { try await Task.sleep(for: .milliseconds(50)) }
            }
            // A window can enforce a minimum size. Keep its measured frame
            // for the confirmation only, without declaring the move successful.
            if let actual = ScreenReader.frame(of: window), !actual.isEmpty {
                return .init(arrangedFrame: actual, verified: false)
            }
        case .focus(let target):
            guard let element else { throw ControlIssue.changed }
            return try await confirm("Focused \(target.name)", otherwise: "Check the text field") {
                ControlNodes.isFocused(element, pid: address.pid)
            }
        case .type(let field, let text):
            guard let element, let selection = field.selection else { throw ControlIssue.changed }
            let caret = NSRange(location: selection.location + text.utf16.count, length: 0)
            return try await confirm("Text inserted", otherwise: "Check the text field") {
                ControlNodes.isFocused(element, pid: address.pid) && ControlNodes.selection(element) == caret
            }
        case .set(let target, let desired):
            guard let element else { throw ControlIssue.changed }
            return try await confirm(
                "Turned \(desired ? "on" : "off") \(target.name)", otherwise: "Check \(target.name) in the app"
            ) {
                ControlNodes.role(of: element) == .checkbox && ControlNodes.checked(element) == desired
            }
        case .press(let target) where element != nil:
            let warning = "Check \(target.name) in the app"
            guard let element, before != .unknown else { return .init(warning, verified: false) }
            return try await confirm("Clicked \(target.name)", otherwise: warning) {
                before.confirmed(by: ControlNodes.pressState(element))
            }
        case .gesture(.choose(let value), let target, _):
            guard let element else { throw ControlIssue.changed }
            return try await confirm("Selected \(value) in \(target.name)", otherwise: step.title) {
                ScreenReader.string(element, kAXValueAttribute) == value
            }
        case .scroll(let direction): return .init("Sent scroll \(direction.rawValue)", verified: false)
        case .key(let key): return .init("Sent \(key.rawValue)", verified: false)
        default: break
        }
        // The driver's transport receipt only means delivery. It doesn't
        // prove an unsupported app changed, or that a drag reached a drop zone.
        return .init(step.title, verified: false)
    }

    private static func visibleFrame(containing frame: CGRect) -> CGRect? {
        guard let primary = NSScreen.screens.first else { return nil }
        return NSScreen.screens.compactMap { screen -> CGRect? in
            let rect = screen.visibleFrame
            let region = CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
            return region.intersects(frame) ? region : nil
        }.max { first, second in
            let a = frame.intersection(first)
            let b = frame.intersection(second)
            return a.width * a.height < b.width * b.height
        }
    }
}
