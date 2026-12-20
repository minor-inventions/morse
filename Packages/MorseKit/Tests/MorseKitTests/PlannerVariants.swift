#if DEBUG
    import Foundation
    import Testing
    @testable import MorseBenchmarks
    @testable import MorseModels

    @Suite struct PlannerVariantTests {
        @Test func balancedOrder() {
            let orders = (1...6).map { round in
                PlannerVariant.order(PlannerVariant.models, round: round).map {
                    $0.model + "/" + ($0.effort?.rawValue ?? "omitted")
                }
            }
            #expect(Set(orders).count == 6)
            for order in orders { #expect(Set(order).count == 3) }
        }

        @Test func resumeInsideRound() {
            let schedule = PlannerVariant.schedule(PlannerVariant.efforts, runs: 6)
            #expect(schedule.count == 21)
            let remaining = schedule.dropFirst(10)
            #expect(remaining.first?.0 == 3)
            #expect(remaining.first?.1.effort == .medium)
            #expect(remaining.count == 11)
            #expect(remaining.last?.0 == 6)
        }

        @Test func captureEffort() throws {
            let providers = ModelProviders(keys: ProviderTestKeys())
            let terra = ModelSelection(connection: .chatGPT(UUID()), modelID: CleanupModel.gptTerra.id)
            for override: ThinkingEffort? in [nil, ThinkingEffort.none, .medium] {
                let planner = try #require(try providers.planner(for: terra, effort: override) as? ResponsesPlanner)
                let variants = PlannerVariant.capture(model: terra.modelID, effort: override)
                #expect(planner.effort == (override ?? .low))
                #expect(variants.map(\.watch) == [false, true])
                #expect(variants.allSatisfy { $0.model == planner.model && $0.effort == planner.effort })
            }
        }

        @Test func requests() throws {
            let providers = ModelProviders(keys: ProviderTestKeys())
            let turn = PlannerTurn(instructions: "test", text: "test", frame: nil)
            var variants: [String] = []
            for variant in PlannerVariant.models + PlannerVariant.efforts {
                let planner = try #require(variant.planner(providers, account: UUID()) as? ResponsesPlanner)
                let request = try planner.request(turn, token: "test")
                let data = try #require(request.httpBody)
                let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
                let model = try #require(body["model"] as? String)
                let effort = (body["reasoning"] as? [String: String])?["effort"]
                variants.append(model + "/" + (effort ?? "omitted"))
                #expect(variant.watch)
            }
            #expect(
                variants == [
                    "gpt-6.1-terra/omitted", "gpt-6.1-terra/none", "gpt-6-luna/none",
                    "gpt-6.1-terra/none", "gpt-6.1-terra/low", "gpt-6.1-terra/medium",
                ])
        }
    }
#endif
