#if DEBUG
    import AppKit
    import Foundation
    import MorseContext
    import MorseCore
    import MorseDecide
    import MorseDo
    import MorseModels
    import MorseShell

    /// The Do it suite's page tasks with nothing on screen (`just do-suite-pages`): each request is routed,
    /// answered or carried out by Morse's own code on a `HiddenPage`, several at once, however busy the Mac is.
    /// What's left out is hearing it, Accessibility and Cua Driver, which `just do-suite` covers.
    /// `--page-eval <jobs.json> <folder> <how many at once>`: a trace per job goes in
    /// the folder, and a line in results.jsonl. live-do grades them.
    public enum PageEval {
        struct Job: Codable, Sendable {
            let run: String
            let say: String
            let address: String
        }
        struct Ended: Codable, Sendable {
            let run: String
            let ending: String
            let ms: Int
        }

        /// Past this a run is stopped: as long as `just do-suite` waits, and room for a busy Mac.
        static let longest: Duration = .seconds(300)

        @MainActor public static func run() async -> Bool {
            let args = CommandLine.arguments
            guard Bundle.main.bundleIdentifier == AppIdentity.dev.bundleID,
                ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] == "1", args.count == 5,
                let width = Int(args[4]),
                let jobs = try? JSONDecoder().decode([Job].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
            else {
                print("Invalid page eval invocation.")
                return false
            }
            let folder = URL(fileURLWithPath: args[3])
            do {
                let (providers, account, variants) = try LivePlannerTasks().connection()
                let planner = try require(variants.first).planner(providers, account: account)
                let browser = try HiddenBrowser(profile: folder.appending(path: "chrome"))
                print("\(planner.provider) \(planner.model)")
                var ended: [Ended] = []
                await withTaskGroup(of: Ended.self) { group in
                    var left = jobs[...]
                    func add() {
                        guard let job = left.popFirst() else { return }
                        group.addTask { await one(job, planner: planner, folder: folder, browser: browser) }
                    }
                    for _ in 0..<max(1, width) { add() }
                    for await result in group {
                        ended.append(result)
                        let lines = ended.compactMap { try? JSONEncoder().encode($0) }
                            .map { String(decoding: $0, as: UTF8.self) }
                        try? Data((lines.joined(separator: "\n") + "\n").utf8)
                            .write(to: folder.appending(path: "results.jsonl"), options: .atomic)
                        add()
                    }
                }
                await browser.quit()
                return true
            } catch let error as BenchmarkIssue { print(error.message) } catch { print("Stopped: \(type(of: error))") }
            return false
        }

        nonisolated private static func one(_ job: Job, planner: any Planner, folder: URL, browser: HiddenBrowser) async
            -> Ended
        {
            let start = ContinuousClock.now
            let trace = LiveTrace(url: folder.appending(path: job.run + ".trace.jsonl"))
            func ended(_ ending: String) -> Ended {
                Ended(run: job.run, ending: ending, ms: Int((start.duration(to: .now) / .milliseconds(1)).rounded()))
            }
            let page: HiddenPage
            do { page = try await HiddenPage.open(job.address, in: browser) } catch { return ended("broken: \(error)") }
            let work = Task {
                try await carryOut(
                    job, planner: planner, page: page, trace: trace,
                    log: StepLog(url: folder.appending(path: job.run + ".steps.jsonl")))
            }
            let timer = Task {
                try await Task.sleep(for: longest)  // timing-ok: the longest a run may take
                work.cancel()
            }
            defer { timer.cancel() }
            let ending: String
            do { ending = try await work.value } catch is CancellationError { ending = "never" } catch let error
                as AgentError
            {
                ending = "failed (AgentError.\(error.name))"
            } catch let error as HiddenPage.Failure { ending = "broken: \(error.why)" } catch {
                // The provider's trouble, not the plan's: live-do runs it again.
                ending = "broken: \(type(of: error))"
            }
            // The page's last report leaves after its last change.
            try? await Task.sleep(for: .milliseconds(300))  // timing-ok: lets the page's own request finish
            await page.close()
            return ended(ending)
        }

        /// The request's way through Morse, as `DoCoordinator` takes one said with the key held.
        nonisolated private static func carryOut(
            _ job: Job, planner: any Planner, page: HiddenPage, trace: LiveTrace, log: StepLog
        ) async throws -> String {
            trace.heard(job.say)
            let context = AssistantIntent.Context(history: [], request: job.say)
            let route = await AssistantIntent.route(
                job.say, context: context, entry: .shortcut, applicationExists: { _ in false })
            var looking = route == .review
            if [.answer, .followUp, .clarify].contains(route) {
                let reply = try await AssistantReply.converse(
                    job.say, planner: planner, history: [], memory: .init(.on), mayDraw: false, spoken: true
                ).reply
                switch reply {
                case .text(let words), .illustrated(let words, _):
                    trace.answered(words)
                    return "finished"
                case .offerLook:
                    trace.answered(AssistantReply.offer)
                    return "finished"
                case .offerAct:
                    trace.answered(AssistantReply.actOffer)
                    return "finished"
                case .look: looking = true
                case .act: break
                }
            } else if [.draw, .edit].contains(route) {
                return "finished"
            }
            let mac = PageMac(page: page)
            let gated = { (confirm: @escaping @Sendable (Confirmation) async -> Bool) in
                GatedExecutor(
                    MacExecutor(
                        input: mac, opener: Opener(workspace: mac), controls: mac, windows: mac, targets: mac,
                        front: { HiddenPage.pid }, say: { _ in }),
                    gate: SafetyGate(decisions: Decisions(model: nil), targets: mac), confirm: confirm)
            }
            let run = AgentRun(
                task: job.say, planner: planner, observer: mac,
                // Nobody stops a countdown here, so it runs out at once.
                executor: looking ? AnswerExecutor(confirm: { _ in true }, gated) : gated { _ in true },
                turns: DoOptions.liveTurns, log: log, released: .now, trace: trace, quick: false)
            switch try await run.run({ _ in }) {
            case .done, .asked: return "finished"
            case .outOfTurns: return "failed (out of turns)"
            }
        }
    }
#endif
