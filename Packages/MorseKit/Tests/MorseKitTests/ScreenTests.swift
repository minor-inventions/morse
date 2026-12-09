import CoreGraphics
import Foundation
import Testing

@testable import MorseContext
@testable import MorseCore

/// docs/adr/0025-morse-looks-at-the-screen-only-when-asked-access.md
@Suite struct ScreenTests {
    private func element(_ label: String, role: String = "StaticText") -> Screen.Element {
        Screen.Element(id: 0, role: role, label: label, frame: CGRect(x: 1, y: 2, width: 3, height: 4))
    }

    @Test("A look keeps at most the element limit, numbered from 1, and says it was cut")
    func elementLimit() {
        let screen = Screen(app: "Safari", elements: (0..<500).map { element("Line \($0)") }).limited()
        #expect(screen.elements.count == Screen.Limits.elements)
        #expect(screen.elements.map(\.id) == Array(1...Screen.Limits.elements))
        #expect(screen.cut)
    }

    @Test("A look stops at the character limit, so one question never carries a whole book")
    func characterLimit() {
        let long = String(repeating: "word ", count: 100)  // 499 characters
        let screen = Screen(app: "Preview", elements: (0..<100).map { _ in element(long) }).limited()
        #expect(screen.elements.reduce(0) { $0 + $1.label.count } <= Screen.Limits.characters)
        #expect(screen.cut)
    }

    @Test("One long label is trimmed, blank ones are dropped, and spacing is tidied")
    func labels() {
        let screen = Screen(
            app: "Notes",
            elements: [
                element("  "), element(String(repeating: "a", count: 2000)), element("Save\n\n  draft", role: "Button"),
            ]
        ).limited()
        #expect(screen.elements.count == 2)
        #expect(screen.elements[0].label.count == Screen.Limits.perLabel + 1)
        #expect(
            screen.elements[1]
                == Screen.Element(
                    id: 2, role: "Button", label: "Save draft", frame: CGRect(x: 1, y: 2, width: 3, height: 4)))
    }

    @Test("A small window isn't cut")
    func notCut() {
        let screen = Screen(app: "Finder", elements: [element("Documents")]).limited()
        #expect(!screen.cut)
        #expect(screen.described.contains("[1] StaticText: Documents"))
        #expect(!screen.described.contains("more in the window"))
    }

    @Test("What's logged is sizes only, never what was on screen")
    func summaryHasNoContent() {
        let screen = Screen(
            app: "Mail", title: "Re: salary", elements: [element("Your salary is 120,000")], picture: Data([1, 2, 3]))
        #expect(!screen.summary.contains("salary"))
        #expect(!screen.summary.contains("Mail"))
        #expect(screen.summary.contains("1 elements"))
        #expect(screen.summary.contains("3 bytes"))
    }

    // MARK: When Morse may look

    private let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 1)

    @Test("Morse looks at an ordinary window")
    func looks() {
        #expect(ScreenPrivacy.verdict(front: safari, secureInput: false, passwordField: false) == .look)
    }

    @Test("Never with secure input held by the app in front (ADR 0016), or a password field focused")
    func secrets() {
        #expect(ScreenPrivacy.verdict(front: safari, secureInput: true, passwordField: false) == .privateScreen)
        #expect(ScreenPrivacy.verdict(front: safari, secureInput: false, passwordField: true) == .privateScreen)
    }

    @Test(
        "Never at a password manager, even with no password field focused",
        arguments: [
            "com.1password.1password", "com.bitwarden.desktop", "com.apple.keychainaccess", "com.apple.Passwords",
        ])
    func passwordManagers(id: String) {
        let front = FrontApp(name: "Passwords", bundleID: id, pid: 2)
        #expect(ScreenPrivacy.verdict(front: front, secureInput: false, passwordField: false) == .privateScreen)
    }
}
