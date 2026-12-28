import Foundation
import Testing

@testable import MorseDo

#if canImport(AppKit)
    import MorseContext
    import MorseCore

    @Suite struct MacObserverTests {
        @Test("Keys go to the app last seen in front: the controls' owner only on a confirmed match")
        func elsewhere() {
            let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 7)
            let terminal = FrontApp(name: "Terminal", bundleID: "com.apple.Terminal", pid: 9)
            #expect(MacObserver.elsewhere(app: safari, front: safari) == nil)
            #expect(MacObserver.elsewhere(app: safari, front: terminal) == "Terminal")
            #expect(MacObserver.elsewhere(app: safari, front: nil) == "an unknown app")
            #expect(MacObserver.elsewhere(app: FrontApp(name: "Safari", bundleID: nil), front: safari) == "Safari")
            #expect(MacObserver.elsewhere(app: nil, front: terminal) == nil)
        }

        @Test("A new or missing target stops observation, but a named app can stay behind another app")
        func targetContinuity() throws {
            let original = FrontApp(name: "Editor", bundleID: "test.editor", pid: 7)
            let restarted = FrontApp(name: "Editor", bundleID: "test.editor", pid: 8)
            let other = FrontApp(name: "Other", bundleID: "test.other", pid: 9)
            try MacObserver.requireTarget(original, after: (other, original))
            try MacObserver.requireTarget(original, after: (original, original))
            #expect(throws: AgentError.stopped) { try MacObserver.requireTarget(original, after: (other, other)) }
            #expect(throws: AgentError.stopped) { try MacObserver.requireTarget(original, after: (other, restarted)) }
            #expect(throws: AgentError.stopped) { try MacObserver.requireTarget(original, after: (other, nil)) }
            #expect(throws: AgentError.stopped) { try MacObserver.requireTarget(nil, after: (other, other)) }
        }

        @Test("Morse and its helpers are never read or captured")
        func morse() {
            #expect(ScreenPrivacy.isMorse("fyi.savi.morse") && ScreenPrivacy.isMorse("fyi.savi.morse.live-test"))
            #expect(ScreenPrivacy.isMorse("fyi.savi.morse.dev"))
            #expect(!ScreenPrivacy.isMorse("fyi.savi.morsel") && !ScreenPrivacy.isMorse(nil))
        }

        @Test("Planner captures omit the apps that host the Guide and Drive overlays")
        func overlayOwners() {
            for owner in [AppIdentity.dev, .release] {
                #expect(ScreenFrame.excludesFromCapture(owner.bundleID))
            }
            #expect(ScreenFrame.excludesFromCapture("fyi.savi.morse.live-test"))
            #expect(ScreenFrame.excludesFromCapture("com.apple.Passwords"))
            #expect(!ScreenFrame.excludesFromCapture("fyi.savi.morsel"))
        }

        @Test("The privacy check fails closed: with no app in front, secure input alone stops the look")
        func privacy() {
            #expect(MacObserver.isPrivate(nil, secret: { _ in true }, passwordField: { _ in false }))
            #expect(!MacObserver.isPrivate(nil, secret: { _ in false }, passwordField: { _ in false }))
            let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 7)
            #expect(MacObserver.isPrivate(safari, secret: { _ in false }, passwordField: { $0 == 7 }))
            #expect(!MacObserver.isPrivate(safari, secret: { _ in false }, passwordField: { _ in false }))
            let manager = FrontApp(name: "Passwords", bundleID: "com.apple.Passwords", pid: 8)
            #expect(MacObserver.isPrivate(manager, secret: { _ in false }, passwordField: { _ in false }))
        }
    }
#endif
