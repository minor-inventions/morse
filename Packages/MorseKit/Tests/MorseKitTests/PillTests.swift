import CoreGraphics
import MorseCore
import Testing

@testable import MorseDictation
@testable import MorseShell

@Suite("The pill at the bottom of the screen")
struct PillTests {
    @Test func hoverUsesVisibleEndsAndIgnoresStaleMeasurements() {
        for origin in [CGPoint.zero, CGPoint(x: -1440, y: 300)] {
            let panel = CGRect(origin: origin, size: CGSize(width: 520, height: 500))
            func over(_ x: CGFloat, _ y: CGFloat, expanded: Bool, width: CGFloat = 162) -> Bool {
                Pill.idleContains(
                    CGPoint(x: panel.midX + x, y: panel.minY + Pill.shadowRoom + y),
                    panel: panel, drawn: CGSize(width: width, height: 37), expanded: expanded)
            }
            #expect(over(47, 12, expanded: false))
            #expect(over(47, 12, expanded: true, width: 46))
            for sign: CGFloat in [-1, 1] {
                #expect(over(sign * 78, 18, expanded: true))
                #expect(!over(sign * 78, 2, expanded: true))
                #expect(!over(sign * 78, 18, expanded: false))
                #expect(!over(sign * 82, 18, expanded: true))
            }
            #expect(!over(0, 38, expanded: true))
            #expect(!over(0, -1, expanded: true))
        }
    }

    @Test func copiedPreview() {
        let preview = Pill(.idle, handsFree: false, hint: "Fn", copied: "A sentence.")
        #expect(Pill(.idle, handsFree: false, copied: "Draft", revision: true) == .copied("Draft", revision: true))
        #expect(preview == .copied("A sentence."))
        #expect(preview.face(hovering: true) == .copied)
        #expect(Pill.clickArea(preview, panel: .zero, drawn: .zero) == nil)
        #expect(Pill(.idle, handsFree: false, blockedBy: "Mail", copied: "A") == .locked("Mail"))
        #expect(Pill(.listening, handsFree: false, copied: "A") == .listening)
        #expect(Pill(.working, handsFree: false, copied: "A") == .working)
    }

    @Test(
        "Shows what Morse is doing",
        arguments: [
            (Pill.Phase.idle, false, Pill.idle),
            (.loading, false, .idle),
            (.listening, false, .listening),
            (.listening, true, .handsFree),
            (.working, false, .working),
            (.working, true, .working),
            (.problem, false, .idle),
        ])
    func state(phase: Pill.Phase, handsFree: Bool, expected: Pill) {
        #expect(Pill(phase, handsFree: handsFree) == expected)
    }

    // A 1440×900 screen with a 24 pt menu bar.
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: 120, height: 30)

    @Test("Sits just above the Dock, centered")
    func aboveDock() {
        let visible = CGRect(x: 0, y: 70, width: 1440, height: 806)  // Dock 70 pt tall
        let frame = Pill.frame(size: size, screen: screen, visible: visible)
        #expect(frame == CGRect(x: 660, y: 80, width: 120, height: 30))
    }

    @Test("Sits near the bottom edge when the Dock is hidden or the app is full screen")
    func noDock() {
        let frame = Pill.frame(size: size, screen: screen, visible: screen)
        #expect(frame == CGRect(x: 660, y: 12, width: 120, height: 30))
    }

    @Test("Stays clear of a Dock on the left, centered in the space that's left")
    func dockOnLeft() {
        let visible = CGRect(x: 80, y: 0, width: 1360, height: 876)
        let frame = Pill.frame(size: size, screen: screen, visible: visible)
        #expect(frame == CGRect(x: 700, y: 12, width: 120, height: 30))
    }

    @Test("Works on a second display placed to the right")
    func secondDisplay() {
        let second = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        let visible = CGRect(x: 1440, y: 0, width: 1920, height: 1055)
        let frame = Pill.frame(size: size, screen: second, visible: visible)
        #expect(frame == CGRect(x: 2340, y: 12, width: 120, height: 30))
    }

    @Test(
        "Voice level: silence is flat, a loud voice is full",
        arguments: [
            (Float(0), 0.0),
            (Audio.silence, 0.0),
            (Float(0.1), 1.0),
            (Float(0.5), 1.0),
        ])
    func level(loudness: Float, expected: Double) {
        #expect(Pill.level(loudness) == expected)
    }

    @Test("Voice level rises with loudness")
    func levelRises() {
        let soft = Pill.level(0.01)
        let normal = Pill.level(0.03)
        #expect(soft > 0 && soft < normal && normal < 1)
    }
}

@Suite("Where the pill takes clicks")
struct PillClickAreaTests {
    let drawn = CGSize(width: 90, height: 30)

    @Test(
        "Only states with something to click take clicks",
        arguments: [
            (Pill.idle, true), (.handsFree, true), (.problem(.noSound), true), (.listening, true), (.working, true),
        ])
    func clickable(pill: Pill, takesClicks: Bool) {
        let area = Pill.clickArea(pill, panel: CGRect(x: 0, y: 0, width: 520, height: 56), drawn: drawn)
        #expect((area != nil) == takesClicks)
    }

    @Test("The area is the drawn pill, bottom-centered, not the whole panel")
    func drawnArea() {
        let panel = CGRect(x: 600, y: 72, width: 520, height: 56)
        let area = Pill.clickArea(.handsFree, panel: panel, drawn: drawn)
        #expect(area == CGRect(x: 815, y: 80, width: 90, height: 30))
    }

    @Test("The faint idle line is easy to hit: at least 100 by 30")
    func idleMinimum() {
        let panel = CGRect(x: 0, y: 0, width: 520, height: 56)
        let area = Pill.clickArea(.idle, panel: panel, drawn: CGSize(width: 40, height: 8))
        #expect(area == CGRect(x: 210, y: 8, width: 100, height: 30))
    }
}

@Suite("Problems in the pill")
struct ProblemTests {
    @Test("A problem shows instead of the idle line, and only while Morse is stuck on it")
    func shows() {
        #expect(Pill(.problem, handsFree: false, problem: .noSound) == .problem(.noSound))
        #expect(Pill(.problem, handsFree: false, problem: nil) == .idle)
        #expect(Pill(.idle, handsFree: false, problem: .noSound) == .idle)
        #expect(Pill(.listening, handsFree: false, problem: .noSound) == .listening)
    }

    @Test(
        "Each problem says what happened and offers its one fix",
        arguments: [
            (
                Problem.pasteNotAllowed, "Copied, not pasted. Morse needs Accessibility to paste.", "Allow…",
                Problem.Fix.systemSettings("Privacy_Accessibility")
            ),
            (
                .keyNeedsAccessibility("Left ⌥"), "Allow Accessibility so Left ⌥ reaches Morse.", "Allow…",
                .systemSettings("Privacy_Accessibility")
            ),
            (.noSound, "No sound from the microphone.", "Open Settings", .systemSettings("Privacy_Microphone")),
            (
                .micNotAllowed, "Morse isn't allowed to use the microphone.", "Open Settings",
                .systemSettings("Privacy_Microphone")
            ),
            (.modelFailed, "Couldn't load the speech model.", "Settings…", .morseSettings("speech")),
            (
                .modelDidntMatch, "The speech model download didn't match, so it wasn't used.", "Settings…",
                .morseSettings("speech")
            ),
            (.cleanup("Your key was refused."), "Your key was refused.", "Settings…", .morseSettings("cleanup")),
        ])
    func fix(problem: Problem, message: String, button: String, fix: Problem.Fix) {
        #expect(problem.message == message)
        #expect(problem.fix?.label == button)
        #expect(problem.fix?.action == fix)
    }

    @Test(
        "Some problems have nothing to fix",
        arguments: [
            (Problem.micWontStart, "Couldn't start the microphone."), (.transcribeFailed, "Couldn't transcribe that."),
            (.askedForMic, "Allow the microphone, then try again."),
        ])
    func noFix(problem: Problem, message: String) {
        #expect(problem.fix == nil)
        #expect(problem.message == message)
    }

    @Test("System Settings pages open by their standard address")
    func settingsURL() {
        #expect(
            Problem.Fix.systemSettings("Privacy_Accessibility").url?.absoluteString
                == "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        #expect(Problem.Fix.morseSettings("speech").url == nil)
    }
}

@Suite("The lock: when the front app blocks the dictation key")
struct PillLockTests {
    @Test("The idle line becomes a lock while keys are blocked")
    func locks() {
        #expect(Pill(.idle, handsFree: false, blockedBy: "Ghostty") == .locked("Ghostty"))
        #expect(Pill(.idle, handsFree: false, blockedBy: nil) == .idle)
    }

    @Test("Listening and problems show over the lock")
    func priority() {
        #expect(Pill(.listening, handsFree: true, blockedBy: "Ghostty") == .handsFree)
        #expect(Pill(.problem, handsFree: false, problem: .noSound, blockedBy: "Ghostty") == .problem(.noSound))
    }

    @Test("Says which app and which key")
    func message() {
        #expect(
            Pill.lockMessage(app: "Ghostty", key: "⌥Space")
                == "Ghostty has Secure Keyboard Entry on, so ⌥Space can't reach Morse.")
        #expect(
            Pill.lockMessage(app: nil, key: "⌥Space")
                == "Secure Keyboard Entry is on, so ⌥Space can't reach Morse.")
    }

    @Test("The lock takes clicks, so you can still talk with a click")
    func clickable() {
        let area = Pill.clickArea(
            .locked("Ghostty"), panel: CGRect(x: 0, y: 0, width: 520, height: 56), drawn: CGSize(width: 30, height: 22))
        #expect(area == CGRect(x: 210, y: 8, width: 100, height: 30))
    }
}

@Suite("First run: the speech model downloading")
struct PillDownloadTests {
    @Test("While loading, a download shows its progress, then preparing")
    func shows() {
        #expect(Pill(.loading, handsFree: false, download: .downloading(0.42)) == .download(.downloading(0.42)))
        #expect(Pill(.loading, handsFree: false, download: .preparing) == .download(.preparing))
        #expect(Pill(.loading, handsFree: false) == .idle)
    }

    @Test("Only while loading: a model downloading in the background after a switch doesn't show")
    func onlyWhileLoading() {
        #expect(Pill(.idle, handsFree: false, download: .downloading(0.5)) == .idle)
        #expect(Pill(.listening, handsFree: false, download: .downloading(0.5)) == .listening)
    }

    @Test("Shows over the lock: the key doesn't do anything yet anyway")
    func overLock() {
        #expect(Pill(.loading, handsFree: false, download: .preparing, blockedBy: "Terminal") == .download(.preparing))
    }

    @Test("Says how far along it is in words")
    func message() {
        #expect(Pill.Download.downloading(0.42).message == "Downloading the speech model · 42%")
        #expect(Pill.Download.downloading(0.999).message == "Downloading the speech model · 99%")
        #expect(Pill.Download.preparing.message == "Preparing the speech model")
    }

    @Test("Clicks pass through it")
    func clicks() {
        let panel = CGRect(x: 0, y: 0, width: 520, height: 56)
        #expect(Pill.clickArea(.download(.preparing), panel: panel, drawn: CGSize(width: 200, height: 30)) == nil)
    }
}

@Suite("First run: what to do, until the first dictation")
struct PillHintTests {
    @Test("Ready and never dictated: says which key to hold")
    func shows() {
        #expect(Pill(.idle, handsFree: false, hint: "⌥Space") == .hint("⌥Space"))
        #expect(Pill.hintMessage(key: "⌥Space", tapKey: "Right ⌥") == "Tap Right ⌥ to talk · Tap again to finish")
        #expect(Pill.hintMessage(key: "⌥Space") == "Hold ⌥Space and talk")
    }

    @Test("Not while loading, listening or working, and not over a problem or the lock")
    func priority() {
        #expect(Pill(.loading, handsFree: false, hint: "⌥Space") == .idle)
        #expect(Pill(.listening, handsFree: false, hint: "⌥Space") == .listening)
        #expect(Pill(.working, handsFree: false, hint: "⌥Space") == .working)
        #expect(Pill(.problem, handsFree: false, problem: .noSound, hint: "⌥Space") == .problem(.noSound))
        #expect(Pill(.idle, handsFree: false, hint: "⌥Space", blockedBy: "Terminal") == .locked("Terminal"))
    }

    @Test("Clicking it starts hands-free, like the idle line, over the whole drawn pill")
    func clickable() {
        let panel = CGRect(x: 0, y: 0, width: 520, height: 56)
        let area = Pill.clickArea(.hint("⌥Space"), panel: panel, drawn: CGSize(width: 170, height: 30))
        #expect(area?.size == CGSize(width: 170, height: 30))
    }

    @Test("A slow cleanup names who it's waiting on; nothing else changes the working pill")
    func slowCleanup() {
        #expect(Pill(.working, handsFree: false, cleaningWith: "Groq") == .cleaning("Groq"))
        #expect(Pill(.working, handsFree: false) == .working)
        #expect(Pill(.idle, handsFree: false, cleaningWith: "Groq") == .idle)
        #expect(Pill.cleaningMessage(provider: "Groq") == "Cleaning up with Groq…")
        #expect(Pill.clickArea(.cleaning("Groq"), panel: .zero, drawn: CGSize(width: 50, height: 30)) == nil)
    }
}
