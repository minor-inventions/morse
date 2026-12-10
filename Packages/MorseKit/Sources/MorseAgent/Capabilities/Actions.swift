import Foundation
import MorseModels
import Synchronization

/// Runs the tools the brain calls in one turn (ADR 0038 decision 3, ADR 0043), and the one
/// place the rules for acting are enforced, whatever the brain asked for:
/// - only a tool this turn offered runs, with arguments its module checks;
/// - one whose effects are on the ask-first list (`Effect.askFirst`) doesn't run without the
///   user's yes; Morse can't ask yet, so it says so and doesn't run it;
/// - a declined action is final for the turn: no other call runs after it;
/// - a done action isn't redone: the same call again is skipped.
/// Logs only counts and tool names, never arguments.
public final class Actions: Sendable {
    let offered: [any DoCapability]
    let mac: any MacActions
    private let state = Mutex(State())

    struct State {
        var declined = false
        var done: Set<String> = []
        var ran = 0
        var refused = 0
    }

    /// `offered`: the Do capabilities this turn's question offered.
    public init(offered: [any DoCapability], mac: any MacActions) {
        self.offered = offered
        self.mac = mac
    }

    /// The Do capabilities a question offers, ready to run on `mac`; nil when it offers none.
    public static func `for`(_ question: Question, on mac: any MacActions) -> Actions? {
        let offered = question.available.compactMap { $0 as? any DoCapability }
        return offered.isEmpty ? nil : Actions(offered: offered, mac: mac)
    }

    /// What came of one call: what Morse says, and what the brain reads back.
    public struct Reply: Sendable, Equatable {
        /// The line to say, or nil for nothing: a done action when the brain already said
        /// what it was doing, or a repeat.
        public var line: String?
        /// For the brain, if the answer goes on: a search's results, or a short note.
        public var result: String
        /// The brain has something to answer from (a search's results): the answer goes on.
        public var goesOn: Bool

        public init(line: String?, result: String, goesOn: Bool = false) {
            self.line = line
            self.result = result
            self.goesOn = goesOn
        }
    }

    /// Runs one call. `spoke`: the brain said something before it.
    public func run(_ call: ToolCall, spoke: Bool) async -> Reply {
        let key = call.name + "\u{1F}" + call.arguments
        let skip: Reply? = state.withLock { state in
            if state.declined { return Reply(line: nil, result: "Not done: an earlier action this turn wasn't.") }
            if state.done.contains(key) { return Reply(line: nil, result: "Already done.") }
            return nil
        }
        if let skip { return skip }
        guard let capability = offered.first(where: { $0.tool.name == call.name }) else {
            return refuse("I can't do that from here.")
        }
        guard !capability.asksFirst else {
            return refuse("I'd need your yes for that, and I can't ask for it yet, so I haven't done it.")
        }
        guard let arguments = ToolArguments(json: call.arguments) else {
            return refuse("I didn't catch what to do.")
        }
        let outcome = await capability.run(arguments, on: mac)
        guard outcome.done else { return refuse(outcome.line) }
        state.withLock {
            $0.done.insert(key)
            $0.ran += 1
        }
        return Reply(
            line: spoke ? nil : outcome.line, result: outcome.result ?? "Done: \(outcome.line)",
            goesOn: outcome.result != nil)
    }

    /// Not run: final for the turn.
    private func refuse(_ line: String) -> Reply {
        state.withLock {
            $0.declined = true
            $0.refused += 1
        }
        return Reply(line: line, result: "Not done: \(line)")
    }

    /// Actions done, and calls not run.
    public var counts: (ran: Int, refused: Int) { state.withLock { ($0.ran, $0.refused) } }
}

extension Capabilities {
    /// What a turn offers: every registered module, show then do, for a cloud brain or one on
    /// this Mac. The Do ones only when the brain may act (`ActionGate`).
    public static func standard(cloud: Bool, actions: Bool = false) -> Capabilities {
        Capabilities(ShowCapabilities.all + DoCapabilities.all, cloud: cloud, actions: actions)
    }
}
