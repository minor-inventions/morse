import ApplicationServices
import Foundation
import MorseContext

/// A closed menu has no clickable frame. Only accept explicit menu paths and
/// keep the target out of planner observations, even when the press fails.
struct MenuCommand: Sendable, Equatable {
    let menu: String
    let title: String

    static let supported = [
        MenuCommand(menu: "View", title: "Zoom In"),
        MenuCommand(menu: "View", title: "Zoom Out"),
        MenuCommand(menu: "View", title: "Actual Size"),
        MenuCommand(menu: "View", title: "Show Sidebar"),
        MenuCommand(menu: "View", title: "Hide Sidebar"),
        MenuCommand(menu: "File", title: "Export as PDF…"),
    ]

    static func parse(_ request: String) -> Self? {
        let text = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("click ") else { return nil }
        var path = text.dropFirst(6)
        if path.last == "." { path = path.dropLast() }
        return supported.first { command in
            let name = command.title.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "…"))
            let menu = command.menu.lowercased()
            return path == "\(name) in the \(menu) menu" || path == "\(name) from the \(menu) menu"
        }
    }

    /// Only direct children. Never visit Recent Items, bookmarks or submenus.
    func resolve<Node>(_ bar: Node, children: (Node) -> [Node]?, name: (Node) -> String?) -> Node? {
        func unique(_ parent: Node, _ wanted: String) -> Node? {
            guard let entries = children(parent), entries.count <= 80 else { return nil }
            var match: Node?
            for entry in entries {
                guard let label = name(entry) else { return nil }
                if label == wanted || (wanted.hasSuffix("…") && label == wanted.dropLast() + "...") {
                    guard match == nil else { return nil }
                    match = entry
                }
            }
            return match
        }
        guard let heading = unique(bar, menu), let menus = children(heading), menus.count == 1 else { return nil }
        return unique(menus[0], title)
    }

    func press(pid: Int32, sight: Sight, prompted: () -> Bool) throws -> String {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        let calls = AccessibilityCalls()
        let deadline = ContinuousClock.now + .milliseconds(450)
        guard let window = ScreenReader.focusedWindow(pid: pid),
            ScreenReader.frame(of: window) == sight.windowFrame,
            ScreenReader.string(window, kAXTitleAttribute) == sight.window,
            let bar = ScreenReader.element(app, kAXMenuBarAttribute),
            let item = resolve(
                bar, children: { calls.value($0, kAXChildrenAttribute) as? [AXUIElement] },
                name: { element in
                    guard ContinuousClock.now < deadline, !Task.isCancelled else { return nil }
                    // Separators have an empty title or explicitly report no value.
                    var value: CFTypeRef?
                    let result = AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &value)
                    if result == .noValue { return "" }
                    return result == .success ? value as? String : nil
                }),
            ScreenReader.string(item, kAXRoleAttribute) == kAXMenuItemRole,
            calls.offers(item, kAXPressAction) == true,
            let current = ScreenReader.focusedWindow(pid: pid), CFEqual(window, current),
            calls.value(app, kAXFrontmostAttribute) as? Bool == true,
            calls.value(item, kAXEnabledAttribute) as? Bool == true,
            let label = ScreenReader.string(item, kAXTitleAttribute),
            label.replacingOccurrences(of: "...", with: "…") == title,
            !prompted(), ContinuousClock.now < deadline
        else { throw StepRefusal("The menu command isn’t available in this window.") }
        try GatedExecutor.stillWanted()
        guard RunReplies.current?.finishIfEmpty() != false else { throw StepRefusal("The request changed.") }
        switch Delivery(calls.perform(item, kAXPressAction)) {
        case .delivered: return "pressed \(menu) > \(title)"
        case .refused: throw StepRefusal("The app refused the menu command.")
        case .uncertain: throw StepRefusal("The app didn’t confirm the menu command.", inputPosted: true)
        }
    }
}

extension AgentRun.State {
    mutating func pressMenu(_ command: MenuCommand) async throws -> AgentRun.Ending {
        try Task.checkCancellation()
        var sight = try await run.observer.observeControls()
        guard sight.front == nil, sight.pid != nil, sight.windowFrame != nil else {
            return .asked("Bring the window you want to the front and try again.", choices: [])
        }
        // Give the gate the real menu label. This number exists only for this one press.
        let number = (sight.controls.map(\.number).max() ?? 0) + 1
        sight.controls.append(
            AppControl(number: number, role: "menu item", label: command.title, value: nil, frame: .zero))
        sight.menuCommand = command
        let start = clock.now
        let step = AgentCommand.pressControl(number)
        do {
            try await run.observer.check()
            try GatedExecutor.stillWanted()
            let effect = try await run.executor.perform(step, on: sight)
            record(.command, verb: step.verb, took: Self.ms(clock.now - start)) {
                .ran(step, line: "press #\(number)", effect: effect, at: $0)
            }
            performed += 1
            return .done("Pressed “\(command.title)”.")
        } catch let refusal as StepRefusal {
            if refusal.inputPosted { return .done("Check the app before trying again. It didn’t confirm the press.") }
            return .asked(refusal.reason, choices: [])
        }
    }
}
