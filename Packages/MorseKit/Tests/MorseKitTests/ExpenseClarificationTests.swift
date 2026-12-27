#if DEBUG
    import MorseContext
    import Testing

    @testable import MorseBenchmarks
    @testable import MorseDo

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

        /// What a question about the amount earns after the executor refused typing into field
        /// `number` of `app`, labelled `label`. The refusal is a real one.
        private func question(
            after app: FakeApp, typingInto number: Int, _ label: String?
        ) async throws -> ExpenseClarification.Question {
            let command = AgentCommand.typeInto(number, "447")
            let refusal = try await #require(throws: StepRefusal.self) { try await app.perform(command).get() }
            let field = AppControl(number: number, role: "text field", label: label, value: nil, frame: .zero)
            let test = ExpenseClarification()
            test.refused(refusal, command, on: Sight(app: "Test", controls: [field]))
            _ = test.followUp(
                task: "", prompt: "Which original amount?", choices: ["All receipts", "Reimbursable only"], remaining: 4
            )
            return test.result
        }

        @Test("A refused step that only moved the focus or selection isn't an amount edit")
        func selectionOnly() async throws {
            for label in ["Original amount", "Revised amount", "Cost center", nil] {
                // Its label changed after it took focus.
                let focused = FakeApp(behind: true, renamedAt: 2)
                #expect(try await question(after: focused, typingInto: 3, label) == .answered)
                #expect(focused.posted == ["focus"])
                // Its set was refused outright, then typing was, after the text was selected.
                let selected = FakeApp(setting: .refused, typing: .refused(StepRefusal("refused")))
                #expect(try await question(after: selected, typingInto: 2, label) == .answered)
                #expect(selected.posted == ["set 447", "focus", "select", "type 447"])
            }
        }

        @Test("A refused step whose text may have landed edits its own field")
        func mayHaveLanded() async throws {
            let partly = StepRefusal("typed in part", inputPosted: true)
            for (label, wanted) in [
                ("Original amount", ExpenseClarification.Question.late), (nil, .late), ("Cost center", .answered),
            ] {
                let set = FakeApp(setting: .ignored, renamedAt: 2)
                #expect(try await question(after: set, typingInto: 2, label) == wanted)
                let part = FakeApp(behind: true, typing: .refused(partly))
                #expect(try await question(after: part, typingInto: 3, label) == wanted)
                let unverified = FakeApp(behind: true, typing: .lost)
                #expect(try await question(after: unverified, typingInto: 3, label) == wanted)
            }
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
