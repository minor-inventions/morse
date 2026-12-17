import CoreGraphics
import Foundation
import Testing

@testable import MorseContext
@testable import MorseCore

/// When Morse may look at the screen.
@Suite struct ScreenTests {
    private let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 1)

    @Test("Morse looks at an ordinary window")
    func looks() {
        #expect(ScreenPrivacy.verdict(front: safari, secureInput: false, passwordField: false) == .look)
    }

    @Test("Never with secure input held by the app in front, or a password field focused")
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
