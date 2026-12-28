import CoreGraphics
import Foundation
import MorseAgentWaiting
import Testing

@testable import MorseShell

@Suite("Something's waiting: the dot and one glance")
struct IdleWaitingTests {
    typealias Agents = IdleMorse.Agents
    let head = CGPoint(x: 500, y: 1000)

    @Test("The first arrival owes one glance; later ones change nothing the face shows")
    func glanceOnce() {
        var agents = Agents()
        let changed1 = agents.update(waiting: true, arrived: .done)
        #expect(changed1)
        #expect(agents.waiting && agents.glance == 1 && !agents.pops)
        #expect(agents.owesGlance(after: 0, asleep: false, reduceMotion: false))
        #expect(!agents.owesGlance(after: 1, asleep: false, reduceMotion: false))
        // Another session finishing, and the list shrinking, keep the same glance.
        agents.update(waiting: true, arrived: .done)
        agents.update(waiting: true, arrived: nil)
        #expect(agents.glance == 1)
    }

    @Test("Needs you pops; one arriving before the glance plays makes it pop too")
    func pops() {
        var agents = Agents()
        agents.update(waiting: true, arrived: .needsYou)
        #expect(agents.pops)
        var held = Agents()
        held.update(waiting: true, arrived: .done)
        held.update(waiting: true, arrived: .needsYou)
        #expect(held.glance == 1 && held.pops)
    }

    @Test("Once everything clears, the next arrival glances again")
    func clearsAndAgain() {
        var agents = Agents()
        agents.update(waiting: true, arrived: .needsYou)
        let changed2 = agents.update(waiting: false, arrived: nil)
        #expect(changed2)
        #expect(!agents.waiting && !agents.pops)
        #expect(!agents.owesGlance(after: 0, asleep: false, reduceMotion: false))
        agents.update(waiting: true, arrived: .done)
        #expect(agents.glance == 2 && !agents.pops)
        let changed3 = agents.update(waiting: true, arrived: nil)
        #expect(!changed3)
    }

    @Test("Asleep or with Reduce Motion the glance waits, or never plays")
    func waitsForWaking() {
        var agents = Agents()
        agents.update(waiting: true, arrived: .done)
        #expect(!agents.owesGlance(after: 0, asleep: true, reduceMotion: false))
        #expect(!agents.owesGlance(after: 0, asleep: false, reduceMotion: true))
        #expect(agents.owesGlance(after: 0, asleep: false, reduceMotion: false))
    }

    @Test("While waiting the eyes rest on the dot; the pointer near him wins")
    func restsOnDot() {
        var morse = IdleMorse()
        #expect(morse.look.gaze == .zero)
        morse.agents.update(waiting: true, arrived: .done)
        #expect(morse.look.waiting)
        #expect(morse.look.gaze == IdleMorse.Tuning.Waiting.gaze)
        #expect(morse.lookBeforeGlance.gaze == .zero)
        morse.look(at: CGPoint(x: head.x + 100, y: head.y), head: head)
        #expect(morse.look.gaze.width > 0)
        morse.look(at: CGPoint(x: head.x + 900, y: head.y), head: head)
        #expect(morse.look.gaze == IdleMorse.Tuning.Waiting.gaze)
        morse.agents.update(waiting: false, arrived: nil)
        #expect(morse.look.gaze == .zero && !morse.look.waiting)
    }

    @Test("Asleep the eyes stay shut on the orange dot; Reduce Motion keeps them centred")
    func asleepAndReduced() {
        var morse = IdleMorse()
        morse.agents.update(waiting: true, arrived: .needsYou)
        morse.lock(true, at: 0)
        #expect(morse.look.closed && morse.look.gaze == .zero && morse.look.waiting)
        morse.wake()
        #expect(morse.look.gaze == IdleMorse.Tuning.Waiting.gaze)
        morse.reduceMotion = true
        #expect(morse.look.gaze == .zero && morse.look.waiting)
    }

    @Test("The dot's gaze fits inside the head")
    func fits() {
        let face = IdleMorse.Head.drawn(height: 16)
        let gaze = face.fit(IdleMorse.Tuning.Waiting.gaze)
        #expect(gaze.width < 0 && gaze.height == 0)
        #expect(face.holds(gaze))
    }
}

@Suite("The hover list of waiting sessions")
struct WaitingRowsTests {
    let start = Date(timeIntervalSince1970: 1_000_000)

    func signal(_ tool: String, _ session: String, _ state: AgentSignal.State, folder: String) -> AgentSignal {
        AgentSignal(tool: tool, session: session, state: state, destination: .init(folder: folder))!
    }

    @Test("Tool and what happened, the folder's last part, needs-you first and marked")
    func rows() {
        var list = Waiting()
        list.receive(signal("codex", "a", .done, folder: "/Users/me/src/savi-portfolio"), at: start)
        list.receive(signal("claude", "b", .needsYou, folder: "/Users/me/nomu"), at: start + 1)
        list.receive(signal("claude", "c", .done, folder: "/Users/me/morse/"), at: start + 2)
        #expect(list.rows.map(\.title) == ["Claude Code needs you", "Claude Code finished", "Codex finished"])
        #expect(list.rows.map(\.folder) == ["nomu", "morse", "savi-portfolio"])
        #expect(list.rows.map(\.needsYou) == [true, false, false])
        #expect(list.rows.first?.id == list.top?.key)
        #expect(list.hidden == 0)
        #expect(
            list.spoken
                == "Claude Code needs you in nomu. Claude Code finished in morse. Codex finished in savi-portfolio.")
    }

    @Test("Answered, cleared or clicked away: the list empties and the dot goes")
    func emptiesTheFace() {
        var list = Waiting()
        var agents = IdleMorse.Agents()
        func show() {
            let arrival = list.takeArrival().map { $0.item.state == .needsYou ? IdleMorse.Arrival.needsYou : .done }
            agents.update(waiting: !list.isEmpty, arrived: arrival)
        }
        list.receive(signal("claude", "a", .needsYou, folder: "/Users/me/nomu"), at: start)
        show()
        list.receive(signal("codex", "b", .done, folder: "/Users/me/site"), at: start + 1)
        show()
        #expect(agents.waiting && agents.pops)
        // PostToolUse: the question was answered. "Needs you" goes; "done" stays, the dot too.
        list.receive(signal("claude", "a", .answered, folder: "/Users/me/nomu"), at: start + 2)
        show()
        #expect(list.rows.map(\.title) == ["Codex finished"])
        #expect(agents.waiting)
        // "Answered" doesn't clear a finished session; going to it does.
        list.receive(signal("codex", "b", .answered, folder: "/Users/me/site"), at: start + 3)
        #expect(list.items.count == 1)
        list.clear(list.top!.key)
        show()
        #expect(list.isEmpty && list.rows.isEmpty && !agents.waiting && !agents.pops)
    }

    @Test("Past three, the rest are counted")
    func more() {
        var list = Waiting()
        for index in 0..<5 {
            list.receive(signal("aider", "s\(index)", .done, folder: "/p\(index)"), at: start + Double(index))
        }
        #expect(list.rows.count == 3 && list.hidden == 2)
        #expect(list.rows.first?.title == "Aider finished")
        #expect(list.spoken.hasSuffix("2 more."))
    }

    @Test("Known tools by their product's name")
    func names() {
        #expect(Waiting.name(of: "claude") == "Claude Code")
        #expect(Waiting.name(of: "codex") == "Codex")
        #expect(Waiting.name(of: "my-tool") == "My-tool")
    }
}
