import AppKit
import MorseContext

extension ControlStep {
    var sentThroughDriver: Bool {
        switch self {
        case .gesture, .window, .menu, .scroll, .key: true
        case .press: needsPicture
        // A named field can be re-identified by Cua. Generic focused fields
        // use the exact AX handle instead of guessing at an unnamed control.
        case .type(let field, _): field.name != "Text field"
        default: false
        }
    }
}

@MainActor enum ControlDelivery {
    static func execute(
        _ step: ControlStep, at address: CuaWindow, driver: CuaConnection, image: CuaImage?,
        window: AXUIElement?, element: AXUIElement?
    ) async throws -> ControlReceipt {
        guard let window, address.valid() else { throw ControlIssue.changed }
        let layout: CGRect?
        if case .window(let position) = step {
            guard let visible = visibleFrame(containing: address.frame) else { throw ControlIssue.unavailable }
            layout = position.frame(in: visible)
        } else {
            layout = nil
        }
        if case .type(let field, _) = step {
            guard let element, field.focused, field.selection != nil, !ControlNodes.secure(element),
                let focus = ScreenReader.element(
                    AXUIElementCreateApplication(address.pid), kAXFocusedUIElementAttribute),
                CFEqual(element, focus), ControlInput.selection(element) == field.selection
            else { throw ControlIssue.changed }
        }
        try await driver.perform(step, at: address, image: image, layout: layout)
        try Task.checkCancellation()
        switch step {
        case .window:
            for _ in 0..<6 {
                if let actual = ScreenReader.frame(of: window), let layout,
                    abs(actual.minX - layout.minX) <= 2, abs(actual.minY - layout.minY) <= 2,
                    abs(actual.width - layout.width) <= 2, abs(actual.height - layout.height) <= 2
                {
                    return .init("Window arranged", verified: true)
                }
                try await Task.sleep(for: .milliseconds(50))
            }
        case .type(let field, let text):
            guard let element, let before = field.selection else { throw ControlIssue.changed }
            for _ in 0..<5 {
                if let after = ControlInput.selection(element), after.length == 0,
                    after.location == before.location + text.utf16.count, !ControlNodes.secure(element)
                {
                    return .init("Text inserted", verified: true)
                }
                try await Task.sleep(for: .milliseconds(60))
            }
            return .init("Check the text field", verified: false)
        case .gesture(.choose(let value), let target, _):
            if let element, ScreenReader.string(element, kAXValueAttribute) == value {
                return .init("Selected \(value) in \(target.name)", verified: true)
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
