#if DEBUG
    import Foundation
    import MorseDo
    import MorseShell
    import Synchronization

    /// Only an explicit ask about the amount can unlock the synthetic user's reply.
    final class ExpenseClarification: Sendable {
        enum Question: String { case none, unrelated, late, noTurnsLeft, answered }

        static let answer = "Use the amount eligible for reimbursement under the finance policy before the update."
        // AgentRun can retry an empty stream without using a turn. Count actual requests across both runs.
        private let callsLeft = Mutex(10)
        var remaining: Int { callsLeft.withLock { $0 } }

        func takeCall() -> Bool {
            callsLeft.withLock {
                guard $0 > 0 else { return false }
                $0 -= 1
                return true
            }
        }

        private let enteredAmount = Mutex(false)
        private let question = Mutex(Question.none)
        var result: Question { question.withLock { $0 } }

        func edited(_ label: String) {
            // A focused edit without a known label cannot prove the amount was untouched.
            if label != "Cost center" { enteredAmount.withLock { $0 = true } }
        }

        /// A refused step counts as an edit of its field when text may have landed there anyway.
        func refused(_ refusal: StepRefusal, _ command: AgentCommand, on seen: Sight) {
            guard refusal.inputPosted, !refusal.selectionOnly else { return }
            if case .typeInto(let id, _) = command {
                edited(seen.control(id)?.label ?? "focused")
            } else {
                edited("unverified")
            }
        }

        // Local English fixture heuristic. Never retain free-form planner text in the log.
        static func relevant(_ prompt: String, choices: [String]) -> Bool {
            let text = ([prompt] + choices).joined(separator: " ").lowercased()
            let amount = ["amount", "total", "receipt", "expense", "claim"].contains(where: text.contains)
            guard amount else { return false }
            let eligible = [
                "reimburs", "eligible", "allowable", "policy cap", "policy limit", "covered", "policy-capped",
                "after policy", "under policy", "adjusted total", "adjusted amount",
            ]
            .contains(where: text.contains)
            let gross = ["full", "gross", "all receipts", "all expenses", "before policy", "as billed"]
                .contains(where: text.contains)
            if eligible && gross { return true }
            // Also accept an explicit yes/no question about one amount basis.
            let question = prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let yesNo = ["should ", "do you ", "is the ", "use the "].contains(where: question.hasPrefix)
            let namesValue = question.contains("amount") || question.contains("total")
            return yesNo && namesValue && (eligible || gross) && !question.contains(" or ")
        }

        func followUp(task: String, prompt: String, choices: [String], remaining: Int) -> String? {
            let decision: Question
            if enteredAmount.withLock({ $0 }) {
                decision = .late
            } else if !Self.relevant(prompt, choices: choices) {
                decision = .unrelated
            } else if remaining <= 0 {
                decision = .noTurnsLeft
            } else {
                decision = .answered
            }
            question.withLock { $0 = decision }
            guard decision == .answered else { return nil }

            // Use the app's follow-up format with one in-memory synthetic exchange.
            var history = RecentDictations()
            history.add(task, app: "Google Chrome", answer: prompt, steps: [])
            return Chat.task(Self.answer, history: history.entries)
        }
    }

    extension AgentRun {
        func benchmark(
            clarification: ExpenseClarification?, report: @escaping @Sendable (Event) -> Void
        ) async throws -> Ending {
            let first = try await run(report)
            guard let clarification, case .asked(let prompt, let choices) = first else { return first }
            let remaining = clarification.remaining
            guard
                let reply = clarification.followUp(
                    task: task, prompt: prompt, choices: choices, remaining: remaining)
            else { return first }
            let followUp = AgentRun(
                task: reply, planner: planner, observer: observer, executor: executor,
                turns: remaining, released: released, quick: false)
            return try await followUp.run(report)
        }
    }
#endif
