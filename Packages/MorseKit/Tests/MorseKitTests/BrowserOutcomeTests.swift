import ApplicationServices
import Foundation
import Testing

@testable import MorseDo

@Suite struct BrowserOutcomeTests {
    /// Application handles are local stand-ins for stable AX identities. No system reads.
    private func read(
        _ shortcut: BrowserShortcut = .next, window: Int32 = 2, focus: Int32 = 3, page: Bool = false,
        tabs: [Int32] = [5, 6, 7], selected: Set<Int32> = [5], missing: Int32? = nil,
        front: Bool = true, moved: Bool = false, secure: Bool = false, childrenOnly: Bool = false,
        changing: Bool = false, label: String = "Find in page"
    ) throws -> BrowserState {
        let node = AXUIElementCreateApplication
        var checked = false
        var listed = false
        let reader = BrowserAX { element, key in
            var id: Int32 = 0
            AXUIElementGetPid(element, &id)
            if id == missing { throw BrowserAX.Failure() }
            switch (id, key) {
            case (1, kAXFrontmostAttribute): return front as NSNumber
            case (1, kAXFocusedWindowAttribute): return node(window)
            case (1, kAXFocusedUIElementAttribute):
                defer { checked = true }
                return node(checked && moved ? 99 : focus)
            case (_, kAXWindowAttribute): return node(window)
            case (window, kAXRoleAttribute): return "AXWindow" as NSString
            case (window, kAXChildrenAttribute): return [node(4), node(9)] as NSArray
            case (4, kAXRoleAttribute): return "AXTabGroup" as NSString
            case (4, kAXTabsAttribute):
                if childrenOnly { return nil }
                defer { listed = true }
                return (changing && listed ? tabs.reversed().map(node) : tabs.map(node)) as NSArray
            case (4, kAXChildrenAttribute): return tabs.map(node) as NSArray
            case (9, kAXRoleAttribute): return "AXWebArea" as NSString
            case (focus, kAXRoleAttribute): return "AXTextField" as NSString
            case (focus, kAXParentAttribute): return node(page ? 9 : window)
            case (focus, kAXDescriptionAttribute):
                #expect(!page)
                return label as NSString
            case (focus, kAXSubroleAttribute): return secure ? kAXSecureTextFieldSubrole as NSString : nil
            case (_, kAXSelectedAttribute): return childrenOnly ? selected.contains(id) as NSNumber : nil
            case (_, kAXSubroleAttribute): return "AXTabButton" as NSString
            case (_, kAXValueAttribute) where tabs.contains(id): return selected.contains(id) as NSNumber
            case (_, kAXTitleAttribute):
                Issue.record("Tab titles cannot identify a tab")
                return "Duplicate" as NSString
            default:
                Issue.record("Unexpected read of \(key)")
                throw BrowserAX.Failure()
            }
        }
        return try reader.read(node(1), shortcut: shortcut)
    }

    @Test func firstTabIdentity() throws {
        let first = try read()
        let last = try read(selected: [7])
        #expect(last.outcome(.first, after: first) == .confirmed)
        #expect(first.outcome(.first, after: first) == .confirmed)
        #expect(last.outcome(.first, after: try read(selected: [6])) == .contradicted)
        #expect(last.outcome(.first, after: try read(tabs: [5, 6])) == .unknown)
    }

    @Test func duplicateTitlesUseIdentities() throws {
        let first = try read()
        let second = try read(selected: [6], childrenOnly: true)
        let last = try read(selected: [7])
        #expect(first.outcome(.next, after: second) == .confirmed)
        #expect(first.outcome(.previous, after: last) == .confirmed)
        #expect(last.outcome(.next, after: first) == .confirmed)
        #expect(first.outcome(.next, after: last) == .contradicted)
        for changed in [
            try read(window: 12, selected: [6]), try read(tabs: [5, 6], selected: [6]),
            try read(tabs: [5, 6, 8], selected: [6]), try read(tabs: [7, 6, 5], selected: [6]),
        ] {
            #expect(first.outcome(.next, after: changed) == .unknown)
        }
        var repeated = first
        repeated.tabs[2] = repeated.tabs[0]
        var after = repeated
        after.selected = 1
        #expect(repeated.outcome(.next, after: after) == .unknown)
        #expect(first.outcome(.next, after: nil) == .unknown)
    }

    @Test func incompleteOrUnstable() {
        #expect(throws: BrowserAX.Failure.self) { try read(missing: 7) }
        #expect(throws: BrowserAX.Failure.self) { try read(changing: true) }
        #expect(throws: BrowserAX.Failure.self) { try read(selected: []) }
        #expect(throws: BrowserAX.Failure.self) { try read(selected: [5, 6]) }
        #expect(throws: BrowserAX.Failure.self) { try read(front: false) }
        #expect(throws: BrowserAX.Failure.self) { try read(moved: true) }
        #expect(throws: BrowserAX.Failure.self) { try read(.find, secure: true) }
        #expect(throws: BrowserAX.Failure.self) { try read(tabs: Array(5...69)) }
    }

    @Test func findMustGainFocusOutsidePage() throws {
        let before = try read(.find, page: true)
        let field = try read(.find, focus: 8)
        let fake = try read(.find, focus: 8, page: true)
        let address = try read(.find, focus: 8, label: "Search or enter website name")
        let same = try read(.find)
        #expect(before.outcome(.find, after: field) == .confirmed)
        #expect(before.outcome(.find, after: fake) == .contradicted)
        #expect(before.outcome(.find, after: address) == .contradicted)
        #expect(before.outcome(.find, after: same) == .unknown)
        #expect(field.outcome(.find, after: field) == .unknown)
    }
}
