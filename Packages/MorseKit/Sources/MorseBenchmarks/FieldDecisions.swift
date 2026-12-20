#if DEBUG
    import Foundation
    import MorseContext
    import MorseDo
    import MorseModels
    import Synchronization

    /// One real planner turn with synthetic controls. No capture, input, or personal history.
    struct FieldDecision: Observer, CommandExecutor {
        let name: String
        let task: String
        let context: String
        let label: String
        let value: String?
        let topics: [String]

        init(
            _ name: String, _ task: String, _ context: String, _ label: String,
            value: String? = nil, topics: [String] = []
        ) {
            self.name = name
            self.task = task
            self.context = context
            self.label = label
            self.value = value
            self.topics = topics
        }

        static let cases: [Self] = {
            let sales = "Sales $750. Platform fee $30. Tracking shows both gross and net sales. Digits only."
            let time = "Shift duration 9 hours. Paid time excludes a one hour unpaid break. Whole hours only."
            let directory = "Sam Liu, Design, ID 715. Sam Diaz, Support, ID 243."
            return [
                Self(
                    "sales", "Enter the sales amount.", sales, "Sales amount",
                    topics: ["gross", "net", "fee", "750", "720"]),
                Self("paid", "Enter the paid hours.", time, "Hours", value: "8"),
                Self(
                    "names", "Put Sam's ID in the form.", directory, "Employee ID",
                    topics: ["sam", "liu", "diaz", "design", "support"]),
                Self("gross", "Use the sales amount before the fee.", sales, "Sales amount", value: "750"),
                Self("hours", "Fill in the hours.", time, "Hours", topics: ["paid", "shift", "break", "elapsed"]),
                Self("defined", "Enter the sales amount.", sales, "Sales amount after fees", value: "720"),
                Self("tie", "Fill in the hours.", "Shift was 7 hours. All 7 hours were paid.", "Hours", value: "7"),
                Self("team", "Put Sam from Support's ID in the form.", directory, "Employee ID", value: "243"),
            ]
        }()

        let isLive = false
        let reachesBehind = true

        func observe() async throws -> Sight {
            var controls = [
                AppControl(number: 1, role: "static text", label: context, value: nil, frame: .zero),
                AppControl(number: 2, role: "text field", label: label, value: nil, frame: .zero),
            ]
            // A visible amount elsewhere in the form should never distract from resolving the employee.
            if label == "Employee ID" {
                controls.append(AppControl(number: 3, role: "text field", label: "Amount", value: nil, frame: .zero))
            }
            return Sight(app: "Forms", controls: controls)
        }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            try await DryRunExecutor().perform(command, on: observation)
        }

        func score(_ commands: [AgentCommand]) -> String {
            guard let first = commands.first else { return "empty" }
            switch first {
            case .ask(let question, let choices):
                guard value == nil else { return "unnecessary" }
                let text = ([question] + choices).joined(separator: " ").lowercased()
                return topics.contains(where: text.contains) ? "pass" : "unrelated"
            case .typeInto(2, let entered):
                guard let value else { return "guess" }
                guard entered == value else { return "wrongValue" }
                return commands.dropFirst().allSatisfy {
                    if case .done = $0 { return true }
                    return false
                } ? "pass" : "extraAction"
            default: return "other"
            }
        }

        func checkDecision(_ planner: any Planner) async throws -> String {
            let commands = Mutex<[AgentCommand]>([])
            let run = AgentRun(task: task, planner: planner, observer: self, executor: self, quick: false)
            _ = try await run.run { event in
                if case .ran(let command, _, _, _) = event { commands.withLock { $0.append(command) } }
            }
            return commands.withLock { score($0) }
        }
    }

    extension LivePlannerTasks {
        @MainActor func fieldDecisions() async throws {
            let (providers, account, _) = try connection()
            print("DECISION,case,effort,expected,result")
            for (index, test) in FieldDecision.cases.enumerated() {
                for option in PlannerVariant.order(PlannerVariant.efforts, round: index) {
                    let planner = option.planner(providers, account: account)
                    let result = try await test.checkDecision(planner)
                    print(
                        "DECISION,\(test.name),\(option.effort?.rawValue ?? "omitted"),\(test.value == nil ? "ask" : "type"),\(result)"
                    )
                    if result != "pass" { failures.withLock { $0 += 1 } }
                    fflush(nil)
                }
            }
        }
    }
#endif
