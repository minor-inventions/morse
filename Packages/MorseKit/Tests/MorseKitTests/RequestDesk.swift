import Foundation
import MorseContext
import MorseDo
import MorseShell

/// A request beside a real session and history, joined the way the app joins them.
@MainActor
final class RequestDesk {
    let session: AgentSession
    var request: Chat.Request?
    var history = RecentDictations()
    var cardOpen = true
    let mail = FrontApp(name: "Mail", bundleID: "com.apple.mail")

    init(clock: ManualClock = ManualClock()) {
        session = AgentSession(clock: clock)
        session.onChange = { [weak self] phase in
            guard let self else { return }
            save(request?.follow(phase, detail: session.failureDetail))
            switch phase {
            case .idle, .listening: request?.leavePill(cardOpen: cardOpen)
            default: break
            }
        }
    }

    func save(_ ending: Chat.Request.Save?) {
        if let ending { request?.recovery = ending.add(to: &history, generation: 1) }
    }

    /// The current work's own ending.
    func end(_ ending: Chat.Request.Ending) {
        if let run = request?.run { save(request?.end(ending, run: run)) }
    }

    func begin(_ kind: Chat.Request.Kind, _ text: String, isLocal: Bool = false) {
        request = Chat.Request(kind, text, id: history.nextID, front: mail, isLocal: isLocal, after: request)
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
