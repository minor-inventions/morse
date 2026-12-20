#if DEBUG
    import Testing
    @testable import MorseBenchmarks

    @Suite struct ExpenseClarificationTests {
        @Test func matchedEfforts() {
            for (mode, efforts) in [
                (BenchmarkMode.clarificationPairs, ["none"]),
                (.clarificationReasoning, ["low", "medium"]),
                (.clarificationAll, ["low", "medium", "none"]),
            ] {
                #expect(mode.workflows == BenchmarkMode.clarificationPairs.workflows)
                for flow in mode.workflows {
                    #expect(mode.variants(for: flow).compactMap { $0.effort?.rawValue }.sorted() == efforts)
                }
            }
        }

        @Test func pairedRequests() {
            let mode = BenchmarkMode.clarificationPairs
            let cases = mode.workflows
            #expect(mode.baseline)
            #expect(cases.map(\.index) == [0, 0, 1, 1, 2, 2])
            #expect(cases.map(\.ambiguous) == [true, false, false, true, true, false])
            #expect(Set(cases.map(\.request)).count == 2)
            #expect(cases.filter(\.ambiguous) == BenchmarkMode.clarification.workflows)
            #expect(cases.filter { !$0.ambiguous } == BenchmarkMode.expensesNone.workflows)
        }

        @Test func matchedCases() {
            let cases = BenchmarkMode.clarification.workflows
            #expect(cases.count == 3)
            #expect(cases == BenchmarkMode.clarificationReplay.workflows)
            #expect(!BenchmarkMode.clarification.baseline)
            for (flow, clear) in zip(cases, BenchmarkMode.expensesNone.workflows) {
                #expect(flow.ambiguous && !clear.ambiguous)
                #expect(flow.kind == .expenses)
                #expect(flow.request.contains("original amount"))
                #expect(!flow.request.contains("eligible"))
                #expect(clear.request.contains("eligible"))
                #expect(flow.memo == clear.memo)
                #expect(flow.expected == clear.expected)
                #expect(flow.efforts.count == 3)
            }
        }

        @Test func relevantBeforeAmount() throws {
            let test = ExpenseClarification()
            #expect(test.result == .none)
            test.edited("Cost center")
            let question = "Which original amount?"
            let reply = try #require(
                test.followUp(
                    task: "Read the memo.", prompt: question,
                    choices: ["All receipts", "Reimbursable only"], remaining: 5))
            #expect(test.result == .answered)
            #expect(reply.contains("Read the memo."))
            #expect(reply.contains(question))
            #expect(reply.contains(ExpenseClarification.answer))
            #expect(!reply.contains("447"))
        }

        @Test func sharedBudget() {
            let test = ExpenseClarification()
            for _ in 0..<10 { #expect(test.takeCall()) }
            #expect(!test.takeCall())
            #expect(test.remaining == 0)
        }

        @Test func amountChoice() {
            #expect(!ExpenseClarification.relevant("Which policy applies to the original expense?", choices: []))
            #expect(!ExpenseClarification.relevant("Should I use the full policy?", choices: []))
            let unclear = ExpenseClarification()
            #expect(
                unclear.followUp(
                    task: "", prompt: "Should I open the oldest eligible expense report?", choices: [], remaining: 3)
                    == nil)
            #expect(unclear.result == .unrelated)
            #expect(ExpenseClarification.relevant("Should I use the reimbursable amount?", choices: []))
            #expect(ExpenseClarification.relevant("Which amount?", choices: ["Before policy", "After policy"]))
            #expect(ExpenseClarification.relevant("Which amount?", choices: ["Full total", "Policy-adjusted total"]))
            #expect(ExpenseClarification.relevant("Which amount?", choices: ["Full total", "Eligible only"]))
        }

        @Test func guardrails() {
            let question = "Should the original amount be the full total or only eligible expenses?"
            let late = ExpenseClarification()
            late.edited("Original amount")
            #expect(late.followUp(task: "", prompt: question, choices: [], remaining: 4) == nil)
            #expect(late.result == .late)
            let unrelated = ExpenseClarification()
            #expect(unrelated.followUp(task: "", prompt: "Which memo?", choices: [], remaining: 4) == nil)
            #expect(unrelated.result == .unrelated)
            let exhausted = ExpenseClarification()
            #expect(exhausted.followUp(task: "", prompt: question, choices: [], remaining: 0) == nil)
            #expect(exhausted.result == .noTurnsLeft)
        }
    }
#endif
