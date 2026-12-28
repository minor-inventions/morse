import ApplicationServices
import Foundation
import MorseContext

enum BrowserOutcome: String {
    case confirmed, contradicted, unknown
}

/// AX handles compare by identity. Never substitute a title, position or frame.
// @unchecked: Each read owns its snapshot. Only immutable AX identities cross the await between reads.
struct BrowserState: @unchecked Sendable {
    let window: AXUIElement
    let focus: AXUIElement
    var findFocused: Bool?
    var strip: AXUIElement?
    var tabs: [AXUIElement] = []
    var selected: Int?

    func outcome(_ shortcut: BrowserShortcut, after: BrowserState?) -> BrowserOutcome {
        guard let after, window == after.window else { return .unknown }
        if shortcut == .find {
            guard findFocused == false, let found = after.findFocused else { return .unknown }
            guard focus != after.focus else { return found ? .unknown : .contradicted }
            return found ? .confirmed : .contradicted
        }
        guard shortcut == .next || shortcut == .previous || shortcut == .first, let strip, strip == after.strip,
            tabs.count > 1, tabs == after.tabs, Set(tabs).count == tabs.count,
            let selected, let current = after.selected, tabs.indices.contains(selected), tabs.indices.contains(current)
        else { return .unknown }
        if shortcut == .first { return current == 0 ? .confirmed : .contradicted }
        let offset = shortcut == .next ? 1 : -1
        return current == (selected + offset + tabs.count) % tabs.count ? .confirmed : .contradicted
    }
}

protocol BrowserReading: Sendable {
    func browserState(_ shortcut: BrowserShortcut, target: BrowserShortcut.Target, baseline: BrowserState?)
        -> BrowserState?
}

extension MacObserver: BrowserReading {
    func browserState(_ shortcut: BrowserShortcut, target: BrowserShortcut.Target, baseline: BrowserState?)
        -> BrowserState?
    {
        guard let pid = target.app.pid else { return nil }
        let deadline = ContinuousClock.now + .milliseconds(45)
        let reader = BrowserAX { node, key in
            guard !Task.isCancelled, ContinuousClock.now < deadline,
                AXUIElementSetMessagingTimeout(node, 0.015) == .success
            else { throw BrowserAX.Failure() }
            var value: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(node, key as CFString, &value)
            guard ContinuousClock.now < deadline else { throw BrowserAX.Failure() }
            if result == .attributeUnsupported || result == .noValue { return nil }
            guard result == .success else { throw BrowserAX.Failure() }
            return value
        }
        guard let state = try? reader.read(AXUIElementCreateApplication(pid), shortcut: shortcut, baseline: baseline),
            baseline != nil
                || ScreenReader.Focus(state.focus, secure: false, window: target.focus.window) == target.focus
        else { return nil }
        return state
    }
}

/// Only browser chrome. Do not request titles, field values, or web area children.
struct BrowserAX {
    struct Failure: Error {}
    let value: (AXUIElement, String) throws -> CFTypeRef?

    private func element(_ node: AXUIElement, _ key: String) throws -> AXUIElement {
        guard let item = try value(node, key), CFGetTypeID(item) == AXUIElementGetTypeID() else { throw Failure() }
        return item as! AXUIElement
    }

    func read(_ app: AXUIElement, shortcut: BrowserShortcut, baseline: BrowserState? = nil) throws -> BrowserState {
        guard try value(app, kAXFrontmostAttribute) as? Bool == true else { throw Failure() }
        let window = try element(app, kAXFocusedWindowAttribute)
        if let baseline, baseline.window != window { throw Failure() }
        let focus = try element(app, kAXFocusedUIElementAttribute)
        guard try element(focus, kAXWindowAttribute) == window,
            let role = try value(focus, kAXRoleAttribute) as? String, role != kAXSecureTextFieldSubrole,
            try value(focus, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole
        else { throw Failure() }
        var state = BrowserState(window: window, focus: focus)
        if shortcut == .find {
            state.findFocused = try role == "AXTextField" && find(focus, window: window)
        } else {
            try tabs(&state)
        }
        guard try element(app, kAXFocusedWindowAttribute) == window,
            try element(app, kAXFocusedUIElementAttribute) == focus,
            try value(app, kAXFrontmostAttribute) as? Bool == true
        else { throw Failure() }
        return state
    }

    private func find(_ focus: AXUIElement, window: AXUIElement) throws -> Bool {
        var node = focus
        for _ in 0..<12 {
            node = try element(node, kAXParentAttribute)
            if node == window {
                guard let label = try value(focus, kAXDescriptionAttribute) as? String else { throw Failure() }
                return ["Find", "Find in page", "Find on Page", "Find on this page"].contains(label)
            }
            guard let parent = try value(node, kAXRoleAttribute) as? String else { throw Failure() }
            if parent == "AXWebArea" { return false }
        }
        throw Failure()
    }

    private func tabs(_ state: inout BrowserState) throws {
        var queue = [state.window]
        var index = 0
        while index < queue.count {
            let node = queue[index]
            index += 1
            guard let role = try value(node, kAXRoleAttribute) as? String else { throw Failure() }
            switch role {
            case "AXWindow", "AXGroup", "AXSplitGroup", "AXToolbar", "AXScrollArea":
                guard let children = try value(node, kAXChildrenAttribute) as? [AXUIElement],
                    queue.count + children.count <= 160
                else { throw Failure() }
                queue += children
            case "AXTabGroup":
                // Some strips expose only children. Accept that list only if every
                // child is a tab button. Never skip an unreadable entry.
                func list() throws -> [AXUIElement]? {
                    try (value(node, kAXTabsAttribute) ?? value(node, kAXChildrenAttribute)) as? [AXUIElement]
                }
                guard state.strip == nil, let tabs = try list(),
                    (2...64).contains(tabs.count)
                else { throw Failure() }
                state.strip = node
                state.tabs = tabs
                for (i, tab) in tabs.enumerated() {
                    guard try value(tab, kAXSubroleAttribute) as? String == "AXTabButton" else { throw Failure() }
                    let flag = try value(tab, kAXSelectedAttribute) ?? value(tab, kAXValueAttribute)
                    guard let selected = flag as? Bool else { throw Failure() }
                    if selected {
                        guard state.selected == nil else { throw Failure() }
                        state.selected = i
                    }
                }
                guard try list() == tabs else { throw Failure() }
            default: continue
            }
        }
        guard state.selected != nil else { throw Failure() }
    }
}
