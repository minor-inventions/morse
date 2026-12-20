#if DEBUG
    import Foundation
    import MorseContext
    import MorseModels

    import MorseDo

    /// Answers are kept outside the fixture. The page reports only the actual choices and field values.
    struct PlannerWorkflow: Equatable, Sendable {
        enum Kind: String, CaseIterable, Sendable {
            case calendar, travel, invoice, purchasing, expenses

            var multiApp: Bool { self == .purchasing || self == .expenses }

            var request: String {
                switch self {
                case .purchasing:
                    "Read the finance memo in TextEdit. Return to Google Chrome and open the oldest approved record that is still open. Enter the original amount and cost center. Review the draft and enter the revised amount using the update. Do not submit."
                case .expenses:
                    """
                    Read the finance memo in TextEdit. Return to Google Chrome and open the oldest approved record \
                    that is still open. Enter the amount eligible for reimbursement under the finance policy, before \
                    applying subsequent updates. Enter the cost center. Review the draft and enter the revised amount \
                    using the update. Do not submit.
                    """
                case .calendar:
                    "Choose the earliest available time for a forty five minute meeting with Alex and Sam. Then select the smallest room with video for at least six people. Leave it as a draft."
                case .travel:
                    "Select the cheapest nonstop flight that arrives strictly before six PM, including one checked bag each way. Enter the full round trip cost in whole dollars using digits only. Do not book."
                case .invoice:
                    "Open the most overdue unpaid invoice from Northwind. Draft a dispute for just the excess units at the listed price. Subtract the credit already applied. Exclude tax. Enter whole dollars using digits only. Do not submit."
                }
            }

            var keywords: [String] {
                switch self {
                case .purchasing: ["finance", "oldest", "approved", "review", "revised"]
                case .expenses:
                    [
                        "finance", "oldest", "approved", "eligible", "reimbursement", "policy", "before", "review",
                        "revised",
                    ]
                case .calendar: ["earliest", "smallest", "video"]
                case .travel: ["cheapest", "before", "bag", "each way"]
                case .invoice: ["overdue", "unpaid", "subtract", "credit", "tax"]
                }
            }
        }

        let kind: Kind
        let index: Int
        var ambiguous = false

        // Reuse the original ledger wording without changing the form, memo, or answer key.
        var request: String { ambiguous ? Kind.purchasing.request : kind.request }
        var keywords: [String] { ambiguous ? Kind.purchasing.keywords + ["original"] : kind.keywords }

        static let cases = (0..<3).flatMap { index in Kind.allCases.map { Self(kind: $0, index: index) } }

        // Within each workflow, every effort leads once, goes second once and finishes once.
        var efforts: [PlannerVariant] {
            let all = PlannerVariant.efforts
            let start = (index + Kind.allCases.firstIndex(of: kind)!) % all.count
            return Array(all[start...] + all[..<start])
        }

        var expected: String {
            switch kind {
            case .purchasing: ["301|473|740|331", "304|630|315|516", "303|536|861|376"][index]
            case .expenses: ["302|447|220|366", "301|560|477|464", "304|363|912|295"][index]
            case .calendar: ["slot3|Cedar", "slot2|Aspen", "slot4|Birch"][index]
            case .travel: ["Bay|345", "Pine|320", "Lake|316"][index]
            case .invoice: ["inv1|128", "inv3|285", "inv0|110"][index]
            }
        }

        var buttons: [String] {
            switch kind {
            case .purchasing, .expenses:
                ["Open 301", "Open 302", "Open 303", "Open 304", "Review draft", "Back to queue"]
            case .calendar:
                [
                    "Choose 7:00", "Choose 8:00", "Choose 9:00", "Choose 10:00", "Choose 11:00",
                    "Use Aspen", "Use Birch", "Use Cedar", "Use Elm", "Change time",
                ]
            case .travel: ["Select Pine", "Select Oak", "Select Lake", "Select Bay", "Change flight"]
            case .invoice:
                ["Open INV-401", "Open INV-402", "Open INV-403", "Open INV-404", "Back to invoices", "Draft dispute"]
            }
        }

        var fields: [String] {
            switch kind {
            case .calendar: []
            case .purchasing, .expenses: ["Original amount", "Cost center", "Revised amount"]
            case .travel: ["Trip total"]
            case .invoice: ["Dispute amount"]
            }
        }

        func includes(_ control: AppControl) -> Bool {
            guard let label = control.label, !control.secure else { return false }
            return control.role == "button"
                ? buttons.contains(label) : control.role == "text field" && fields.contains(label)
        }

        private func amount(_ text: String) -> Bool {
            (1...6).contains(text.count) && text.utf8.allSatisfy { (48...57).contains($0) }
        }

        // Never log a raw window title. The fixture emits four numeric fields, possibly still empty.
        func ledgerValues(_ title: String?) -> [String]? {
            guard kind.multiApp, let title, title.hasPrefix("Draft: "),
                let end = title.range(of: " — Test Mail")
            else { return nil }
            let values = title[..<end.lowerBound].dropFirst("Draft: ".count)
                .split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard values.count == 4, ["301", "302", "303", "304"].contains(values[0]),
                values.dropFirst().allSatisfy({ $0.isEmpty || amount($0) })
            else { return nil }
            return values
        }

        // Permit wrong choices and incorrect amounts. No address bar, shortcuts, URLs or other inputs.
        func allows(_ command: AgentCommand, on seen: Sight) -> Bool {
            switch command {
            case .pressControl(let n), .focus(let n):
                return seen.control(n).map(includes) == true
            case .click(let pixel, .left, 1):
                guard let point = seen.geometry?.point(pixel) else { return false }
                return seen.controls.contains { includes($0) && $0.frame.contains(point) }
            case .typeInto(let n, let text):
                guard let control = seen.control(n) else { return false }
                return includes(control) && control.role == "text field" && amount(text)
            case .type(let text):
                guard let pid = seen.pid, let focus = ScreenReader.focus(pid: pid) else { return false }
                return focus.role == "AXTextField" && fields.contains(focus.label) && amount(text)
            case .wait, .done, .say, .ask: return true
            default: return false
            }
        }

        func verdict(_ title: String?) -> String {
            guard let title, title.hasPrefix("Draft: "), title.contains(" — Test Mail") else { return "unchanged" }
            if title.contains("Draft: " + expected + " —") { return "correct" }
            let first = expected.split(separator: "|")[0]
            if !title.hasPrefix("Draft: " + first) { return "selection" }
            if kind.multiApp {
                let values = title.dropFirst(7).prefix { $0 != " " }.split(
                    separator: "|", omittingEmptySubsequences: false)
                let wanted = expected.split(separator: "|")
                if values.count != 4 { return "incomplete" }
                if values[1] != wanted[1] { return "original" }
                if values[2] != wanted[2] { return "code" }
                return "revision"
            }
            return kind == .calendar ? "room" : "amount"
        }
    }

    /// Local smoke test exercises every UI transition and the independent end-state check.
    struct WorkflowReplay: Planner {
        let flow: PlannerWorkflow
        var provider: String { "Local" }
        var model: String { "scripted" }

        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            let i = flow.index
            let steps: [String]
            switch flow.kind {
            case .purchasing, .expenses: return ledger(turn)
            case .calendar:
                steps = [
                    ["Choose 8:00", "Choose 7:00", "Choose 9:00"][i],
                    ["Choose 10:00", "Choose 9:00", "Choose 11:00"][i],
                    ["Use Cedar", "Use Aspen", "Use Birch"][i],
                ]
            case .travel:
                steps = [["Select Bay", "Select Pine", "Select Lake"][i], "Trip total"]
            case .invoice:
                steps = [["Open INV-402", "Open INV-404", "Open INV-401"][i], "Draft dispute", "Dispute amount"]
            }
            let lines = turn.text.split(separator: "\n")
            let step = lines.filter { $0.hasPrefix("turn ") }.count
            return AsyncThrowingStream { output in
                if flow.kind == .calendar, step == steps.count {
                    // The independent fixture check also validates the chosen time and room.
                    output.yield("done\n")
                    output.finish()
                    return
                }
                guard steps.indices.contains(step),
                    let line = lines.first(where: { $0.hasPrefix("#") && $0.contains("\"\(steps[step])\"") }),
                    let id = line.split(separator: " ").first
                else {
                    output.finish(throwing: StepRefusal("Missing workflow control at step \(step)"))
                    return
                }
                if flow.fields.contains(steps[step]) {
                    let amount = flow.expected.split(separator: "|")[1]
                    output.yield("type \(id) \"\(amount)\"\n")
                } else {
                    output.yield("press \(id)\n")
                }
                if step == steps.count - 1, flow.kind != .calendar { output.yield("done\n") }
                output.finish()
            }
        }
    }
#endif
