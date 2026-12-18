import MorseContext
import Testing

@testable import MorseDictation
@testable import MorseShell

@Suite("Paste into the app that started the take")
struct PasteTargetTests {
    @Test(
        "Missing focus and non-text controls copy without a paste key",
        arguments: [
            FocusedField.Focus.missing, .role("AXButton"), .role("AXWebArea"), .role("AXWindow"),
            .role("AXStaticText"), .role("AXList"),
        ])
    func noField(_ focus: FocusedField.Focus) {
        let target = PasteTarget(pid: 41, secureInput: false, passwordField: false, focus: focus)
        #expect(target.decision(frontPID: 41, allowed: true) == .copyForLater)
        #expect(target.decision(frontPID: 72, allowed: true) == .copy(.pasteAppChanged))
        #expect(target.decision(frontPID: 41, allowed: false) == .copy(.pasteNotAllowed))
        let secret = PasteTarget(pid: 41, secureInput: true, passwordField: false, focus: focus)
        #expect(secret.decision(frontPID: 41, allowed: true) == .discard(.privatePasteStopped))
    }

    @Test("A password remains concealed even if it was first detected at paste time")
    func passwordAtPaste() {
        let target = PasteTarget(pid: 41, secureInput: false, passwordField: false, focus: .password)
        #expect(target.decision(frontPID: 41, allowed: true) == .paste(41, concealed: true))
        #expect(target.decision(frontPID: nil, allowed: true) == .discard(.privatePasteStopped))
    }

    @Test(
        "Native text controls and unverifiable custom fields keep accepting paste",
        arguments: [
            FocusedField.Focus.unknown, .role("AXTextArea"), .role("AXTextField"),
            .role("AXComboBox"), .role("AXGroup"), .role("AXCustomEditor"),
        ])
    func textOrUnknown(_ focus: FocusedField.Focus) {
        let target = PasteTarget(pid: 41, secureInput: false, passwordField: false, focus: focus)
        #expect(target.decision(frontPID: 41, allowed: true) == .paste(41, concealed: false))
    }

    @Test(
        "T3 Code can expose the composer as a web container or omit the focused element",
        arguments: [
            FocusedField.Focus.missing, .unknown, .role("AXWebArea"), .role("AXWindow"), .role("AXGroup"),
            .role("AXScrollArea"), .role("AXStaticText"), .role("AXTextArea"), .role("AXTextField"),
        ])
    func t3Composer(_ focus: FocusedField.Focus) {
        let app = FrontApp(name: "T3 Code (Beta)", bundleID: "com.t3tools.t3code", pid: 41)
        let target = PasteTarget(pid: app.pid, secureInput: false, passwordField: false, focus: focus, app: app)
        #expect(target.decision(frontPID: 41, allowed: true) == .paste(41, concealed: false))
        #expect(target.decision(frontPID: 42, allowed: true) == .copy(.pasteAppChanged))
        #expect(target.decision(frontPID: 41, allowed: false) == .copy(.pasteNotAllowed))
    }

    @Test func desktopAndCustomEditors() {
        func result(_ id: String, _ focus: FocusedField.Focus) -> PasteTarget.Decision {
            let app = FrontApp(name: "Test", bundleID: id, pid: 41)
            return PasteTarget(pid: 41, secureInput: false, passwordField: false, focus: focus, app: app)
                .decision(frontPID: 41, allowed: true)
        }
        #expect(result("com.apple.finder", .role("AXGroup")) == .copyForLater)
        #expect(result("com.apple.finder", .role("AXTextField")) == .paste(41, concealed: false))
        #expect(result("com.t3tools.t3code", .role("AXButton")) == .copyForLater)
        #expect(result("com.t3tools.t3code", .password) == .paste(41, concealed: true))
        #expect(result("com.apple.Terminal", .missing) == .paste(41, concealed: false))
        #expect(result("com.microsoft.VSCode", .role("AXWebArea")) == .paste(41, concealed: false))
    }

    @Test("The user switches apps while cleanup is pending")
    func switched() {
        let target = PasteTarget(pid: 41, secureInput: false, passwordField: false)
        #expect(target.decision(frontPID: 41, allowed: true) == .paste(41, concealed: false))
        #expect(target.decision(frontPID: 72, allowed: true) == .copy(.pasteAppChanged))
        #expect(Problem.pasteAppChanged.message == "Copied: you switched apps.")
        #expect(Problem.pasteAppChanged.fix == nil)
    }

    @Test(
        "Unknown processes cannot match, even with the same missing ID",
        arguments: [(nil, 41), (41, nil), (nil, nil), (0, 0), (-1, -1)] as [(Int32?, Int32?)])
    func unknown(start: Int32?, front: Int32?) {
        let target = PasteTarget(pid: start, secureInput: false, passwordField: false)
        #expect(target.decision(frontPID: front, allowed: true) == .copy(.pasteAppUnknown))
        #expect(Problem.pasteAppUnknown.message == "Copied. Couldn't verify the app.")
    }

    @Test(
        "Only a verified paste may use protected text. There is no copy or history fallback.",
        arguments: [(true, false), (false, true), (true, true)])
    func secret(secure: Bool, password: Bool) {
        let target = PasteTarget(pid: 41, secureInput: secure, passwordField: password)
        #expect(target.decision(frontPID: 41, allowed: true) == .paste(41, concealed: true))
        #expect(target.decision(frontPID: 72, allowed: true) == .discard(.privatePasteStopped))
        #expect(target.decision(frontPID: nil, allowed: true) == .discard(.privatePasteStopped))
        let unknown = PasteTarget(pid: nil, secureInput: secure, passwordField: password)
        #expect(unknown.decision(frontPID: 41, allowed: true) == .discard(.privatePasteStopped))
        #expect(!HistoryRule.mayList(secureInput: secure, passwordField: password))
        #expect(!HistoryRule.mayKeep(historyOn: true, secureInput: secure, passwordField: password))
    }

    @Test("Without Accessibility, only ordinary text is copied and the pill offers Allow")
    func permission() {
        let ordinary = PasteTarget(pid: 41, secureInput: false, passwordField: false)
        #expect(ordinary.decision(frontPID: 41, allowed: false) == .copy(.pasteNotAllowed))
        for (secure, password) in [(false, true), (true, false)] {
            let target = PasteTarget(pid: 41, secureInput: secure, passwordField: password)
            #expect(target.decision(frontPID: 41, allowed: false) == .discard(.privatePasteNotAllowed))
        }
        #expect(Problem.privatePasteNotAllowed.fix?.action == .accessibility)
        #expect(Problem.privatePasteNotAllowed.message == "Nothing copied or pasted. Morse needs Accessibility.")
    }

    @Test("loginwindow in front (no app active) takes no paste: ordinary text is copied, private text discarded")
    func loginwindow() {
        let front = PasteTarget.frontPID(88, bundleID: "com.apple.loginwindow")
        #expect(front == nil)
        #expect(PasteTarget.frontPID(41, bundleID: "com.apple.TextEdit") == 41)
        // Even when loginwindow was also "in front" at key-down, so the two processes match.
        let ordinary = PasteTarget(pid: 88, secureInput: false, passwordField: false)
        #expect(ordinary.decision(frontPID: front, allowed: true) == .copy(.pasteAppUnknown))
        let secret = PasteTarget(pid: 88, secureInput: true, passwordField: false)
        #expect(secret.decision(frontPID: front, allowed: true) == .discard(.privatePasteStopped))
    }
}
