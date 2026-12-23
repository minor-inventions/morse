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
        /// The calendar questions through `calendar find` and on screen (`CalendarBenchmark`).
        case calendar
        /// The same on this Mac's real calendars and the Calendar app (`CalendarLiveBenchmark`).
        case calendarLive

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

    /// Only remove synthetic documents and profiles after their new app instances have quit.
    @MainActor final class BenchmarkWorkspace {
        nonisolated init() {}
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        private var removable = true

        func create() throws {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }

        func remove() {
            if removable { try? FileManager.default.removeItem(at: folder) }
        }

        func close(_ processes: NSRunningApplication?...) async throws {
            let apps = processes.compactMap { $0 }
            for app in apps { app.terminate() }
            // Give even a cancelled trial a bounded shutdown. Never retry over a live profile.
            let closed = await Task { @MainActor in
                let deadline = ContinuousClock.now + .seconds(5)
                // A command-line test can miss Workspace's termination notification.
                // Signal zero only checks whether the process still exists.
                while apps.contains(where: {
                    !$0.isTerminated && (kill($0.processIdentifier, 0) == 0 || errno != ESRCH)
                }) {
                    guard ContinuousClock.now < deadline else { return false }
                    try? await Task.sleep(for: .milliseconds(50))  // timing-ok: bounded shutdown before profile removal
                }
                return true
            }.value
            guard closed else {
                removable = false
                throw BenchmarkIssue("A test app did not quit. Preserved its temporary workspace.")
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
                if mode == .calendarLive {
                    let live = CalendarLiveBenchmark()
                    try await live.run(runs: runs)
                    print("Failed trials", live.failures)
                    return live.failures == 0
                }
                if mode == .calendar {
                    let calendar = CalendarBenchmark()
                    try await calendar.run(runs: runs)
                    print("Failed trials", calendar.failures)
                    return calendar.failures == 0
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
