import CoreGraphics
import MorseCore
import Testing

@testable import MorseDictation
@testable import MorseShell

@Suite("The pill at the bottom of the screen")
struct PillTests {
    @Test func hoverReversesDuringMeasurement() {
        let panel = CGRect(x: 0, y: 0, width: 520, height: 500)
        let mark = CGSize(width: 46, height: 20)
        let label = CGSize(width: 162, height: 37)
        let measured: [Pill.Face: CGSize] = [.mark: mark, .key: label]
        var stage = PillStage()
        #expect(stage.capsuleSize(measured: [:], last: label) == label)
        // Publishing a measurement rechecks the pointer synchronously. The returning
        // face can still be fading out and won't send another geometry change.
        for (last, x, expected) in [(mark, 0.0, label), (label, 100.0, mark)] {
            let point = CGPoint(x: panel.midX + x, y: Pill.shadowRoom + 15)
            _ = stage.hover(Pill.idleContains(point, panel: panel, drawn: last, expanded: stage.hovering))
            #expect(stage.capsuleSize(measured: measured, last: last) == expected)
        }
    }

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

    @Test(
        "Center above the Dock or bottom inset on the active display",
        arguments: [
            (0, 1440, 0, 70, 660, 80), (0, 1440, 0, 0, 660, 12),
            (0, 1440, 80, 0, 700, 12), (1440, 1920, 0, 0, 2340, 12),
        ])
    func position(left: Int, width: Int, side: Int, bottom: Int, x: Int, y: Int) {
        let screen = CGRect(x: left, y: 0, width: width, height: 900)
        let visible = CGRect(x: left + side, y: bottom, width: width - side, height: 876 - bottom)
        let size = CGSize(width: 120, height: 30)
        #expect(Pill.frame(size: size, screen: screen, visible: visible) == CGRect(x: x, y: y, width: 120, height: 30))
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
            (.hint("⌥Space"), true), (.download(.preparing), false),
        ])
    func clickable(pill: Pill, takesClicks: Bool) {
        let area = Pill.clickArea(pill, panel: CGRect(x: 0, y: 0, width: 520, height: 56), drawn: drawn)
        #expect((area != nil) == takesClicks)
    }

    @Test("Idle and locked pills have a minimum hit area", arguments: [Pill.idle, .locked("Ghostty")])
    func idleMinimum(_ pill: Pill) {
        let panel = CGRect(x: 0, y: 0, width: 520, height: 56)
        let area = Pill.clickArea(pill, panel: panel, drawn: CGSize(width: 40, height: 8))
        #expect(area == CGRect(x: 210, y: 8, width: 100, height: 30))
    }

    @Test("The area is the drawn pill, bottom-centered, not the whole panel")
    func drawnArea() {
        let panel = CGRect(x: 600, y: 72, width: 520, height: 56)
        let area = Pill.clickArea(.handsFree, panel: panel, drawn: drawn)
        #expect(area == CGRect(x: 815, y: 80, width: 90, height: 30))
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
        "Recovery opens the right settings, or offers no action",
        arguments: [
            (Problem.pasteNotAllowed, Problem.Fix.systemSettings("Privacy_Accessibility") as Problem.Fix?),
            (.keyNeedsAccessibility("Left ⌥"), .systemSettings("Privacy_Accessibility")),
            (.noSound, .systemSettings("Privacy_Microphone")), (.micNotAllowed, .systemSettings("Privacy_Microphone")),
            (.modelFailed, .morseSettings("speech")), (.modelDidntMatch, .morseSettings("speech")),
            (.cleanup("Refused"), .morseSettings("cleanup")),
            (.micWontStart, nil), (.transcribeFailed, nil), (.askedForMic, nil),
        ])
    func fix(problem: Problem, expected: Problem.Fix?) {
        #expect(problem.fix?.action == expected)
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
        #expect(Pill(.listening, handsFree: true, blockedBy: "Ghostty") == .handsFree)
        #expect(Pill(.problem, handsFree: false, problem: .noSound, blockedBy: "Ghostty") == .problem(.noSound))
    }
}

@Suite("First run: the speech model downloading")
struct PillDownloadTests {
    @Test("While loading, a download shows its progress, then preparing")
    func shows() {
        #expect(Pill(.loading, handsFree: false, download: .downloading(0.42)) == .download(.downloading(0.42)))
        #expect(Pill(.loading, handsFree: false, download: .preparing) == .download(.preparing))
        #expect(Pill(.loading, handsFree: false) == .idle)
        #expect(Pill(.idle, handsFree: false, download: .downloading(0.5)) == .idle)
        #expect(Pill(.listening, handsFree: false, download: .downloading(0.5)) == .listening)
        #expect(Pill(.loading, handsFree: false, download: .preparing, blockedBy: "Terminal") == .download(.preparing))
        #expect(Pill.Download.downloading(0.999).message == "Downloading the speech model · 99%")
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

    @Test("A slow cleanup names who it's waiting on; nothing else changes the working pill")
    func slowCleanup() {
        #expect(Pill(.working, handsFree: false, cleaningWith: "Groq") == .cleaning("Groq"))
        #expect(Pill(.working, handsFree: false) == .working)
        #expect(Pill(.idle, handsFree: false, cleaningWith: "Groq") == .idle)
        #expect(Pill.clickArea(.cleaning("Groq"), panel: .zero, drawn: CGSize(width: 50, height: 30)) == nil)
    }
}
