#if DEBUG
    import AppKit
    import MorseContext
    import MorseCore
    import MorseDo
    import MorseModels

    enum BenchmarkMode: String {
        case tasks, models, fields, workflows, droppedSelection, fieldReplay, workflowReplay, preflight, fieldDecisions
        case ledger, ledgerReplay, ledgerNone, expensesNone
        case clarification, clarificationReplay, clarificationPairs, clarificationReasoning, clarificationAll

        var paired: Bool {
            self == .clarificationPairs || self == .clarificationReasoning || self == .clarificationAll
        }
        var asksForClarification: Bool { self == .clarification || self == .clarificationReplay || paired }
        var multiApp: Bool { self == .ledger || self == .ledgerReplay || baseline || asksForClarification }
        var baseline: Bool { self == .ledgerNone || self == .expensesNone || self == .clarificationPairs }

        func variants(for flow: PlannerWorkflow) -> [PlannerVariant] {
            if baseline { return flow.efforts.filter { $0.effort == ThinkingEffort.none } }
            if self == .clarificationReasoning {
                let variants = flow.efforts.filter { $0.effort != ThinkingEffort.none }
                return flow.ambiguous ? variants : variants.reversed()
            }
            return flow.efforts
        }

        var workflows: [PlannerWorkflow] {
            if self == .droppedSelection { return PlannerWorkflow.cases.filter { $0.kind == .calendar } }
            if asksForClarification {
                return (0..<3).flatMap { index -> [PlannerWorkflow] in
                    let ambiguous = PlannerWorkflow(kind: .expenses, index: index, ambiguous: true)
                    guard paired else { return [ambiguous] }
                    let explicit = PlannerWorkflow(kind: .expenses, index: index)
                    return index.isMultiple(of: 2) ? [ambiguous, explicit] : [explicit, ambiguous]
                }
            }
            return PlannerWorkflow.cases.filter {
                self == .expensesNone ? $0.kind == .expenses : $0.kind.multiApp == multiApp
            }
        }
    }

    struct BenchmarkIssue: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    func require(_ condition: Bool, file: String = #fileID, line: Int = #line) throws {
        guard condition else { throw BenchmarkIssue("Benchmark check failed at \(file):\(line)") }
    }

    func require<T>(_ value: T?, file: String = #fileID, line: Int = #line) throws -> T {
        guard let value else { throw BenchmarkIssue("Missing value at \(file):\(line)") }
        return value
    }

    public enum PlannerBenchmark {
        @MainActor public static func run() async -> Bool {
            let args = CommandLine.arguments
            guard Bundle.main.bundleIdentifier == AppIdentity.dev.bundleID,
                ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] == "1",
                args.count == 4, args[1] == "--planner-benchmark", let mode = BenchmarkMode(rawValue: args[2]),
                let runs = Int(args[3]), (1...12).contains(runs)
            else { print("Invalid Morse Dev benchmark invocation."); return false }
            let runner = LivePlannerTasks()
            do {
                if mode == .preflight {
                    print(
                        "Accessibility", AXIsProcessTrusted(), "screen recording", ScreenFrame.isAllowed,
                        "Cua Driver", CuaHelper.bundledVerified)
                    let (providers, id, _) = try runner.connection()
                    let models = try await providers.models(for: .chatGPT(id))
                    guard models.contains(where: { $0.id == CleanupModel.gptTerra.id && $0.supports(.assistant) })
                    else {
                        throw BenchmarkIssue("Morse Dev's ChatGPT catalog does not include Terra for Assistant.")
                    }
                    print("Morse Dev connected to ChatGPT. Terra is available.")
                    return AXIsProcessTrusted() && ScreenFrame.isAllowed && CuaHelper.bundledVerified
                }
                if mode == .fieldDecisions {
                    try await runner.fieldDecisions()
                } else {
                    try await runner.tasks(mode, runs: runs)
                }
                let count = runner.failures.withLock { $0 }
                print("Failed trials", count)
                return count == 0
            } catch let error as BenchmarkIssue { print(error.message) } catch let error as StepRefusal {
                print(error.reason)
            } catch is ChatGPTError { print("Check ChatGPT sign-in in Morse Dev.") } catch {
                print("Benchmark stopped", String(describing: type(of: error)))
            }
            return false
        }
    }
#endif
