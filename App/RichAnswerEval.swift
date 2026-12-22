#if DEBUG
    import AppKit
    import MorseCore
    import MorseDo
    import MorseModels
    import MorseShell

    private struct EmptyDesktop: Observer {
        func observe() async throws -> Sight { Sight(app: nil) }
    }

    extension AppModel {
        static let richSamples: [(String, String, String)] = [
            (
                "comparison", "Which Mac should I pick for daily builds? I can spend up to $2,000.",
                """
                I’d pick the **M4 Pro**. It saves 26 seconds per build over the M4 and leaves $201 in your budget.

                | Chip | Price | Build time |
                | --- | ---: | ---: |
                | M4 | $1,299 | 74 s |
                | M4 Pro | $1,799 | 48 s |
                | M4 Max | $2,999 | 39 s |

                At 20 builds a day, you’d save **8 minutes and 40 seconds**.
                """
            ),
            (
                "code", "How do I get the fastest build time in Swift?",
                """
                Use `min()` to find the shortest build time.

                ```Swift
                let times = [74, 48, 39]
                if let best = times.min() {
                    print(best)
                }
                ```
                Output: 39

                If the array is empty, `min()` returns `nil` and the print statement is skipped.

                [Swift reference](https://developer.apple.com/documentation/swift/sequence/min())
                """
            ),
            (
                "plan", "Plan a relaxed waterfront walk with coffee and a sunset stop.",
                """
                Start at the **Ferry Building** and follow the waterfront north to **Aquatic Park**.

                1. **Ferry Building · 2:00** Grab a coffee and browse the market.
                2. **Pier 7 · 3:00** Walk to the end for a view of the Bay Bridge.
                3. **Pier 23 · 4:00** Follow the Embarcadero north and pause for a snack.
                4. **Aquatic Park · Sunset** Find a seat on the steps facing the water.
                """
            ),
            (
                "short", "How long would five builds take?",
                "Five builds would take **4 minutes** at 48 seconds each, running one after another."
            ),
        ]

        func snapshotRich(_ look: String, save: (NSWindow, String) -> Void) async {
            for (name, question, answer) in Self.richSamples {
                var history = RecentDictations()
                history.add(question, app: "Morse", answer: answer, steps: [])
                pill.showsChat = true
                pill.chat = Chat.turns(history: history.entries)
                let panel = snapshotPill(.chat(.ready), level: 0)
                try? await Task.sleep(for: .milliseconds(500))
                save(panel, "pill-chat-rich-\(name)\(look)")
            }
        }

        /// Fixed synthetic inputs. No screen, real history, computer control or execution of examples.
        func evaluateRichAnswers(_ folder: URL) async {
            var lines = [String]()
            func note(_ text: String) {
                lines.append(text)
                try? lines.joined(separator: "\n").write(
                    to: folder.appendingPathComponent("results.txt"), atomically: true, encoding: .utf8)
            }
            do {
                let planner = try assistant.makePlanner()
                note(planner.provider + " " + planner.model)
                for (name, question, _) in Self.richSamples {
                    let extra = [
                        "comparison":
                            " Compare these sample prices and build times in a table. M4 $1299 74 s, M4 Pro $1799 48 s, M4 Max $2999 39 s.",
                        "code": " Give a Swift code example for [74, 48, 39] and the expected output.",
                        "plan": " Give four numbered stops in San Francisco.",
                        "short": " Each build takes 48 seconds, one after another.",
                    ]
                    let run = AgentRun(
                        task: question + (extra[name] ?? ""), planner: planner, observer: EmptyDesktop(),
                        executor: DryRunExecutor(), quick: false, richAnswer: true)
                    do {
                        guard case .done(let answer?) = try await run.run({ _ in }) else {
                            note(name + " incomplete"); continue
                        }
                        let blocks = RichReply(answer).blocks
                        let passed = blocks.contains { block in
                            switch (name, block) {
                            case ("comparison", .table(let t)): t.bars.count >= 1 && t.rows.count == 3
                            case ("code", .code(_, let source, _)): source.contains("min(")
                            case ("plan", .steps(let items)): items.count == 4
                            case ("short", .paragraph(let s)): blocks.count == 1 && s.contains("4")
                            default: false
                            }
                        }
                        note(name + (passed ? " passed" : " check format"))
                        try answer.write(
                            to: folder.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
                    } catch let error as AgentError { note(name + " failed " + error.description) } catch let failure
                        as AssistantError
                    { note(name + " failed " + failure.spoken(provider: planner.provider)) } catch {
                        note(name + " failed " + String(describing: type(of: error)))
                    }
                }
                note("done")
            } catch { note("planner unavailable") }
        }
    }
#endif
