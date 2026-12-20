#if DEBUG
    import Foundation
    import MorseContext
    import MorseDo
    import Testing
    @testable import MorseBenchmarks
    @testable import MorseModels

    @Suite struct PlannerWorkflowTests {
        @Test func balanced() {
            #expect(PlannerWorkflow.cases.count == 15)
            for kind in PlannerWorkflow.Kind.allCases {
                let cases = PlannerWorkflow.cases.filter { $0.kind == kind }
                for position in 0..<3 {
                    #expect(Set(cases.compactMap { $0.efforts[position].effort }) == [.none, .low, .medium])
                }
            }
        }

        @Test func scoring() {
            for flow in PlannerWorkflow.cases {
                #expect(flow.verdict("Draft: \(flow.expected) — Test Mail") == "correct")
                #expect(flow.verdict("Draft: \(flow.expected)0 — Test Mail") != "correct")
                #expect(flow.verdict("Draft: list — Test Mail") != "correct")
                #expect(flow.verdict(nil) != "correct")
            }
        }
    }

    extension PlannerWorkflowTests {
        @Test func expenseSchedule() {
            let mode = BenchmarkMode.expensesNone
            #expect(mode.baseline)
            #expect(mode.workflows == (0..<3).map { PlannerWorkflow(kind: .expenses, index: $0) })
            #expect(BenchmarkMode.ledger.workflows.count == 6)
            #expect(BenchmarkMode.workflows.workflows.count == 9)
        }

        @Test func droppedSelection() {
            let mode = BenchmarkMode.droppedSelection
            #expect(mode.workflows == BenchmarkMode.workflows.workflows.filter { $0.kind == .calendar })
            #expect(mode.workflows.flatMap { mode.variants(for: $0) }.count == 9)
            for flow in mode.workflows {
                let slot = flow.expected.split(separator: "|")[0]
                #expect(flow.verdict("Draft: \(slot) — Test Mail") == "room")
            }
        }

        @Test func ledgerValues() {
            let flow = PlannerWorkflow(kind: .expenses, index: 0)
            let title = "Draft: 302|412|220| — Test Mail - Google Chrome"
            #expect(flow.ledgerValues(title) == ["302", "412", "220", ""])
            #expect(flow.ledgerValues("Draft: 302|412|220|366 — Test Mail") == ["302", "412", "220", "366"])
            #expect(PlannerWorkflow(kind: .invoice, index: 0).ledgerValues(title) == nil)
            #expect(flow.ledgerValues("Draft: 302|412|220|366 — Other") == nil)
            #expect(flow.ledgerValues(nil) == nil)
            for payload in ["305|||", "302|text||", "302|1,2||", "302|1234567||", "302|||9|", "302||", "302|４||"] {
                #expect(flow.ledgerValues("Draft: " + payload + " — Test Mail") == nil)
            }
        }

        @Test func ledgerScoring() {
            let cases = PlannerWorkflow.cases.filter { $0.kind.multiApp }
            #expect(cases.count == 6)
            for flow in cases {
                var values = flow.expected.split(separator: "|").map(String.init)
                for (i, reason) in ["selection", "original", "code", "revision"].enumerated() {
                    let saved = values[i]
                    values[i] = "999"
                    #expect(flow.verdict("Draft: " + values.joined(separator: "|") + " — Test Mail") == reason)
                    values[i] = saved
                }
            }
        }

        @Test func ledgerBoundaries() {
            let editor = CuaWindowRef(pid: 123, id: 456, bounds: .zero)
            let browser = CuaWindowRef(pid: 789, id: 101, bounds: .zero)
            #expect(FinanceMemo.destination("TextEdit", editor: editor, browser: browser) == editor)
            #expect(FinanceMemo.destination("Chrome", editor: editor, browser: browser) == browser)
            #expect(FinanceMemo.destination("Mail", editor: editor, browser: browser) == nil)
            let flow = PlannerWorkflow(kind: .expenses, index: 0)
            let sight = Sight(
                app: "Test",
                controls: [
                    AppControl(number: 3, role: "text field", label: "Cost center", value: nil, frame: .zero),
                    AppControl(number: 1, role: "text field", label: "Location", value: nil, frame: .zero),
                    AppControl(number: 2, role: "button", label: "Review draft", value: nil, frame: .zero),
                ])
            #expect(flow.allows(.typeInto(3, "999"), on: sight))
            #expect(!flow.allows(.typeInto(3, "999\n"), on: sight))
            #expect(!flow.allows(.typeInto(1, "999"), on: sight))
            #expect(!flow.allows(.typeInto(2, "999"), on: sight))
            #expect(!flow.allows(.open(.app("Mail")), on: sight))
        }
    }
#endif
