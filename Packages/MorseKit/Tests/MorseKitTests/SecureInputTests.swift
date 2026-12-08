import Testing

@testable import MorseContext

@Suite("Secure input counts only in the app Morse pastes into")
struct SecureInputTests {
    let claude = FrontApp(name: "Claude", bundleID: "com.anthropic.claudefordesktop", pid: 500)
    let chrome = SecureInput.Holder(pid: 900, parent: 1, bundleID: "com.google.Chrome")

    @Test func offIsNeverSecret() {
        #expect(!SecureInput.isSecret(on: false, holders: [chrome], front: claude))
    }

    @Test func theFrontAppHoldingItIsSecret() {
        let terminal = FrontApp(name: "Terminal", bundleID: "com.apple.Terminal", pid: 700)
        let holder = SecureInput.Holder(pid: 700, parent: 1, bundleID: "com.apple.Terminal")
        #expect(SecureInput.isSecret(on: true, holders: [holder], front: terminal))
    }

    @Test func aHelperOfTheFrontAppHoldingItIsSecret() {
        let front = FrontApp(name: "Chrome", bundleID: "com.google.Chrome", pid: 900)
        let child = SecureInput.Holder(pid: 950, parent: 900, bundleID: nil)
        let helper = SecureInput.Holder(pid: 960, parent: 1, bundleID: "com.google.Chrome.helper")
        #expect(SecureInput.isSecret(on: true, holders: [child], front: front))
        #expect(SecureInput.isSecret(on: true, holders: [helper], front: front))
    }

    @Test func anotherAppHoldingItIsNotSecret() {
        // Chrome in the background with a password tab open, Claude in front.
        let control = SecureInput.Holder(pid: 884, parent: 1, bundleID: "com.apple.universalcontrol")
        #expect(!SecureInput.isSecret(on: true, holders: [chrome, control], front: claude))
    }

    @Test func anUnknownHolderOrFrontAppIsSecret() {
        #expect(SecureInput.isSecret(on: true, holders: [], front: claude))
        #expect(SecureInput.isSecret(on: true, holders: [chrome], front: nil))
        let noPID = FrontApp(name: "Claude", bundleID: "com.anthropic.claudefordesktop", pid: nil)
        #expect(SecureInput.isSecret(on: true, holders: [chrome], front: noPID))
    }

    @Test func aSimilarButDifferentBundleIsNotTheFrontApp() {
        // "com.google.Chrome" must not match "com.google.ChromeCanary".
        let canary = SecureInput.Holder(pid: 901, parent: 1, bundleID: "com.google.ChromeCanary")
        let front = FrontApp(name: "Chrome", bundleID: "com.google.Chrome", pid: 900)
        #expect(!SecureInput.isSecret(on: true, holders: [canary], front: front))
    }
}
