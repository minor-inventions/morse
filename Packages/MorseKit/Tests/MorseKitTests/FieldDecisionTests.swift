#if DEBUG
    import MorseDo
    import Testing
    @testable import MorseBenchmarks

    @Suite struct FieldDecisionTests {
        @Test func separateQuestionFromGuess() throws {
            let sales = try #require(FieldDecision.cases.first { $0.name == "sales" })
            let question = AgentCommand.ask("Which total?", choices: ["Gross", "Net"])
            #expect(sales.score([question]) == "pass")
            #expect(sales.score([.typeInto(2, "720"), question]) == "guess")
            #expect(sales.score([.ask("Which currency?", choices: [])]) == "unrelated")
        }

        @Test func checkTargetAndValue() throws {
            let defined = try #require(FieldDecision.cases.first { $0.name == "defined" })
            #expect(defined.score([.typeInto(2, "720"), .done(nil)]) == "pass")
            #expect(defined.score([.typeInto(1, "720")]) != "pass")
            #expect(defined.score([.typeInto(2, "750")]) == "wrongValue")
            #expect(defined.score([.ask("Which total?", choices: ["Gross", "Net"])]) == "unnecessary")
        }

        @Test func livePromptThroughDryRun() async throws {
            let decision = try #require(FieldDecision.cases.first { $0.name == "team" })
            let planner = ScriptedPlanner(pieces: ["type #2 \"243\"\ndone\n"])
            #expect(try await decision.checkDecision(planner) == "pass")
            let request = try #require(planner.asked.withLock { $0.first })
            #expect(request.frame == nil)
            #expect(request.text.contains(decision.context))
            #expect(request.text.contains("#2 text field"))
        }
    }
#endif
