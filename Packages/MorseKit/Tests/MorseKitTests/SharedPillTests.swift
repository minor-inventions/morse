import CoreGraphics
import Foundation
import MorseContext
import MorseCore
import MorseDecide
import Testing

@testable import MorseDo
@testable import MorseShell

/// One pill for dictation and the assistant: the assistant's session while it shows anything.
@Suite struct SharedPillTests {
    typealias Session = SharedPill.Session

    @Test("An idle session leaves the pill to dictation, whatever dictation shows")
    func idleLeavesDictation() {
        for dictation in [Pill.idle, .listening, .working, .problem(.noSound), .hint("⌥Space")] {
            #expect(SharedPill.shown(dictation: dictation, session: Session(.idle)) == dictation)
        }
    }

    @Test(
        "Each phase of the session has its face in the pill",
        arguments: [
            (Session(.listening("")), Pill.Assist.listening("")),
            (Session(.listening("open gmail")), .listening("open gmail")),
            (Session(.thinking("open gmail")), .working("Working on it…")),
            (
                Session(.thinking("what is two plus two"), said: "Two plus two is four."),
                .saying(step: "Working on it…", words: "Two plus two is four.", speaking: false)
            ),
            (
                Session(.finished(nil), said: "Two plus two is four."),
                .ended(.done, "Two plus two is four.", speaking: false)
            ),
            (Session(.finished("4"), said: "Two plus two is four."), .ended(.done, "4", speaking: false)),
            (Session(.acting("Opening mail.google.com")), .working("Opening mail.google.com")),
            (
                Session(.acting("Typing “hi”"), said: "I wrote hi.", speaking: true),
                .saying(step: "Typing “hi”", words: "I wrote hi.", speaking: true)
            ),
            (Session(.confirming(.init(target: "Send", remaining: 2))), .confirming(label: "Send", remaining: 2)),
            (
                Session(.confirming(.init(target: "Notes", remaining: 2, action: .replace(.plain)))),
                .confirming(label: "Replace the text in “Notes”", remaining: 2)
            ),
            (Session(.finished("Sent."), speaking: true), .ended(.done, "Sent.", speaking: true)),
            (Session(.finished(nil)), .ended(.done, "Done", speaking: false)),
            (Session(.failed("No planner")), .ended(.failed, "No planner", speaking: false)),
            (Session(.stopped("You took over"), speaking: true), .ended(.stopped, "You took over", speaking: false)),
        ])
    func faces(session: Session, assist: Pill.Assist) {
        #expect(SharedPill.shown(dictation: .idle, session: session) == .assistant(assist))
    }

    @Test("A countdown names the target app and action, even when the planner says something else")
    func countdownLabels() {
        let send = Session(.confirming(.init(target: "Send", remaining: 3, app: "Gmail")), said: "Delete")
        #expect(SharedPill.assist(send) == .confirming(label: "Send in Gmail", remaining: 3))
        let replace = Session(
            .confirming(.init(target: "Body", remaining: 2, action: .replace(.plain), app: "Mail")))
        #expect(SharedPill.assist(replace) == .confirming(label: "Replace the text in “Body” in Mail", remaining: 2))
        let unknown = Session(.confirming(.init(target: "Send", remaining: 1)))
        #expect(SharedPill.assist(unknown) == .confirming(label: "Send", remaining: 1))
        let icon = Session(.confirming(.init(target: "#6", remaining: 2, action: .press, app: "Mail")))
        #expect(SharedPill.assist(icon) == .confirming(label: "Press #6 in Mail", remaining: 2))
        let point = Session(.confirming(.init(target: "this click", remaining: 2, action: .click)))
        #expect(SharedPill.assist(point) == .confirming(label: "Click marked point", remaining: 2))
    }

    @Test("Only an action appearing under the pointer or replacing a hovered draft waits for clicks")
    func countdownClicks() {
        let action = CGRect(x: 190, y: 456, width: 176, height: 32)
        func delay(_ point: CGPoint, chat: Bool = false, draft: Bool = false) -> Duration {
            SharedPill.countdownDelay(
                inChat: chat, replacingTyping: draft, action: action, pointer: point, panelHeight: 500)
        }
        let overAction = CGPoint(x: 256, y: 28)
        let overCancel = CGPoint(x: 168, y: 28)
        #expect(delay(overAction) == .milliseconds(350))
        #expect(delay(overCancel) == .zero)
        #expect(delay(CGPoint(x: 256, y: 60)) == .zero)
        #expect(delay(overAction, chat: true) == .zero)
        #expect(delay(overCancel, chat: true, draft: true) == .milliseconds(350))
    }

    @Test(
        "The button names keys that can submit without showing the typed text",
        arguments: [("draft\n", "Return"), ("draft\t ", "Tab and Space"), ("draft\t\n", "Tab and Return")])
    func typedReturn(draft: String, keys: String) async {
        let field = AppControl(
            number: 5, role: "text field", label: "Message", value: nil, frame: .zero)
        let gate = SafetyGate(decisions: Decisions(model: nil))
        let seen = Sight(app: "Mail", controls: [field])
        guard case .confirm(let step) = await gate.check(.typeInto(5, draft), on: seen) else {
            Issue.record("Missing countdown")
            return
        }
        let session = Session(.confirming(.init(target: step.target, remaining: 2, action: step.action, app: step.app)))
        let pill = SharedPill.shown(dictation: .idle, session: session)
        let label = "Type with \(keys) in “Message” in Mail"
        #expect(pill == .assistant(.confirming(label: label, remaining: 2)))
        let turn = Chat.Turn(id: "1", request: "Reply", steps: [], reply: nil, live: true)
        #expect(turn.message(during: pill)?.text == label)
    }

    @MainActor @Test("The fill follows each tick and never runs ahead of the session")
    func countdownFill() {
        #expect(SharedPill.countdownFill(remaining: 3, elapsed: 0) == 0)
        #expect(SharedPill.countdownFill(remaining: 3, elapsed: 1.2) == 1.0 / 3)
        #expect(SharedPill.countdownFill(remaining: 2, elapsed: 0) == 1.0 / 3)
        #expect(SharedPill.countdownFill(remaining: 2, elapsed: 0.5) == 0.5)
        #expect(SharedPill.countdownFill(remaining: 1, elapsed: 1) == 1)
    }

    @Test("The open card holds the pill, with dictation inside it, until a request takes over")
    func chat() {
        #expect(SharedPill.shown(dictation: .idle, session: Session(.idle), chatOpen: true) == .chat(.ready))
        #expect(SharedPill.shown(dictation: .listening, session: Session(.idle), chatOpen: true) == .chat(.listening))
        #expect(SharedPill.shown(dictation: .working, session: Session(.idle), chatOpen: true) == .chat(.working))
        #expect(
            SharedPill.shown(dictation: .problem(.noSound), session: Session(.idle), chatOpen: true)
                == .problem(.noSound))
        #expect(
            SharedPill.shown(dictation: .idle, session: Session(.listening("")), chatOpen: true)
                == .assistant(.listening("")))
        let card = Pill.chat(.ready)
        #expect(card.face(hovering: false) == .compose)
        let panel = CGRect(x: 0, y: 0, width: 520, height: 420)
        #expect(Pill.clickArea(card, panel: panel, drawn: CGSize(width: 400, height: 92)) != nil)
    }

    @Test("A failure is one short line in the pill; the whole of it is for the chat")
    func shortFailures() {
        let errors: [AgentError] = [
            .privateScreen, .nothingPlanned, .runaway, .noApp("Microsoft Excel"), .stopped, .inputUnconfirmed,
            .plannerStopped,
        ]
        for error in errors {
            #expect(error.line.count <= 45, "\(error.name): \(error.line)")
            #expect(!error.line.hasSuffix("."))
        }
    }

    @Test("After one Esc the pill says the next one stops, in place of the step or what was said")
    func escapeArmed() {
        for phase in [AgentSession.Phase.thinking("go"), .acting("Clicking")] {
            #expect(
                SharedPill.assist(Session(phase, said: "On it", escapeArmed: true)) == .working("Esc again to stop"))
        }
    }

    @Test("The assistant's faces: one line, a caption, or the countdown, which alone takes clicks")
    func assistFaces() {
        let panel = CGRect(x: 0, y: 0, width: 520, height: 72)
        let drawn = CGSize(width: 300, height: 40)
        #expect(Pill.assistant(.working("Clicking")).face(hovering: false) == .strip)
        #expect(Pill.assistant(.ended(.done, "Done", speaking: false)).face(hovering: false) == .strip)
        #expect(Pill.assistant(.saying(step: "a", words: "b", speaking: false)).face(hovering: false) == .caption)
        let countdown = Pill.assistant(.confirming(label: "Send", remaining: 3))
        #expect(countdown.face(hovering: false) == .countdown)
        #expect(countdown.surface(hovering: false) == .solid)
        #expect(Pill.clickArea(countdown, panel: panel, drawn: drawn)?.size == drawn)
        #expect(Pill.clickArea(.assistant(.working("Clicking")), panel: panel, drawn: drawn) == nil)
        // An ending opens the chat on click.
        #expect(Pill.clickArea(.assistant(.ended(.done, "Done", speaking: true)), panel: panel, drawn: drawn) != nil)
    }
}

/// The countdown also shows on screen, at what it's about to act on.
@Suite struct CountdownPlaceTests {
    private struct Under: TargetReader {
        var label: String
        func hit(at point: CGPoint) async -> ScreenReader.Hit? {
            ScreenReader.Hit(role: "AXButton", label: label, window: "New Message", pid: 42)
        }
        func focus(pid: Int32) async -> ScreenReader.Hit? { nil }
    }

    private let send = AppControl(
        number: 3, role: "button", label: "Send", value: nil, frame: CGRect(x: 10, y: 10, width: 60, height: 20))
    private var seen: Sight {
        Sight(
            app: "Mail", pid: 42, window: "New Message",
            picture: Sight.Picture(
                jpeg: Data([0xFF, 0xD8]),
                geometry: FrameGeometry(
                    pixels: CGSize(width: 1000, height: 500), display: CGRect(x: 0, y: 0, width: 2000, height: 1000))),
            controls: [send])
    }

    private func place(_ command: AgentCommand) async -> CGRect? {
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: Under(label: "Send"))
        guard case .confirm(let confirmation) = await gate.check(command, on: seen) else { return nil }
        return confirmation.place
    }

    @Test("A control's countdown sits on the control; a click's on the point it clicks")
    func places() async {
        #expect(await place(.pressControl(3)) == send.frame)
        // Pixel (100, 100) of a 1000-wide picture of a 2000-point display is point (200, 200).
        #expect(
            await place(.click(PixelPoint(100, 100), button: .left, count: 1))
                == SafetyGate.spot(CGPoint(x: 200, y: 200)))
    }

    @Test("Where it shows never makes two countdowns differ")
    func equality() {
        #expect(
            Confirmation(target: "Send", source: "rules", place: .zero) == Confirmation(target: "Send", source: "rules")
        )
        #expect(
            AgentSession.Countdown(target: "Send", remaining: 3, place: .zero)
                == AgentSession.Countdown(target: "Send", remaining: 3))
    }
}
