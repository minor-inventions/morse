import Foundation
import MorseContext
import MorseDo
import MorseShell
import Testing

/// A request beside a real session and history, joined the way the app joins them.
@MainActor
final class RequestDesk {
    let session: AgentSession
    var request: Chat.Request?
    var history = RecentDictations()
    var cardOpen = true
    /// The model selection, as a number that goes up when it changes.
    var generation = 1
    let mail = FrontApp(name: "Mail", bundleID: "com.apple.mail")

    init(clock: ManualClock = ManualClock()) {
        session = AgentSession(clock: clock)
        session.onChange = { [weak self] phase in self?.follow(phase) }
    }

    private func follow(_ phase: AgentSession.Phase) {
        save(request?.follow(phase, detail: session.failureDetail, cardOpen: cardOpen))
    }

    /// The entry the card offers something on.
    var offered: RecentDictations.Entry? {
        request?.recovery?.target(in: history.entries, generation: generation)
    }

    func save(_ ending: Chat.Request.Save?) {
        if let ending { request?.recovery = ending.add(to: &history) }
    }

    /// The current work's own ending.
    func end(_ ending: Chat.Request.Ending) {
        if let run = request?.run { save(request?.end(ending, run: run)) }
    }

    func begin(_ kind: Chat.Request.Kind, _ text: String, isLocal: Bool = false) {
        request = Chat.Request(
            kind, text, id: history.nextID, generation: generation, front: mail, isLocal: isLocal, after: request)
    }

    /// Refused before it ran.
    func refuse(_ why: String) {
        end(.failed(why))
        session.couldNotStart(why)
        follow(session.phase)
    }

    /// A spoken request the mic refused, so there was never one to begin.
    func refuseTake(_ why: String) {
        _ = request?.follow(.listening(""), cardOpen: false)
        session.couldNotStart(why)
    }

    func draw() throws -> RecentDictations.Entry {
        let visual = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: "Test", model: "scripted")
        let saved = visual.commit("Draw a load balancer", into: &history)
        try #require(saved)
        return try #require(history.entries.first)
    }

    func failEdit(of drawing: RecentDictations.Entry) {
        if let revision = drawing.visual?.flow.revision, let request {
            self.request?.offerRetry(revision, request.live?.request ?? "", of: drawing.id, in: history.entries)
        }
        session.preview(.thinking("Edit"))
        session.preview(.finished("I couldn’t finish that drawing. Try again."))
    }

    /// A Background task that may have sent mail, one step after the countdown.
    func sendMail() {
        begin(.task, "Reply to Ana")
        session.preview(.thinking("Reply to Ana"))
        step("Clicking Reply")
        request?.correct("Say Tuesday")
        request?.step(StepWords.goingAhead("Send"), progress: nil, during: .confirming(Self.send))
        step("Clicking Send")
    }

    func step(_ words: String) {
        session.preview(.acting(words))
        request?.step(words, progress: .step(words), during: session.phase)
    }

    static let send = AgentSession.Countdown(target: "Send", remaining: 1, app: "Mail")
    static let sendSteps = ["Clicking Reply", StepWords.goingAhead("Send"), "Clicking Send"]

    func answer(_ text: String, with words: String) async {
        begin(.text, text)
        session.answer(text) { words }
        await settled()
    }

    func settled() async {
        for _ in 0..<500 where session.phase.isRunning { await Task.yield() }
    }
}
