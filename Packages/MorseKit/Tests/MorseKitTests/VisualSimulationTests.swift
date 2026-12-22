import Foundation
import MorseShell
import MorseVisuals
import Testing

@Suite struct VisualSimulationTests {
    @Test func normalizedRule() throws {
        let engine = try Simulation(
            output: "Thrust", rule: "a b *", failure: "Compressor", controls: ["Airflow", "Fuel"],
            stages: ["Compressor: Raises pressure."])
        #expect(engine.audit == [0.175, 0.5, 0.35, 0.175, 0])
        #expect(engine.value([0.7, 0.5, 0.5]) == 0.35)
        #expect(engine.value([1.1, 0, 0]) == nil)
        #expect(engine.value([.nan, 0, 0]) == nil)
        let three = try Simulation(
            output: "Yield", rule: "a b + c *", failure: nil, controls: ["A", "B", "C"], stages: [])
        #expect(three.value([1, 1, 1]) == 1)
        let inverse = try Simulation(
            output: "Speed", rule: "a 1 b 0.5 * - *", failure: nil, controls: ["Gravity", "Distance"], stages: [])
        #expect(try #require(inverse.value([0.5, 0.9, 0.5])) < #require(inverse.value([0.5, 0.2, 0.5])))
    }
    @Test func invalidRules() {
        for rule in [
            "", "a b", "a b + +", "b", "a b * 0 *", "a b c * *", "a b /", "NaN a b + +", "a b * alert()",
            "a b * 1000 *", String(repeating: "a ", count: 64),
        ] {
            #expect(throws: VisualError.self) {
                try Simulation(output: "Result", rule: rule, failure: nil, controls: ["A", "B"], stages: [])
            }
        }
        #expect(throws: VisualError.self) {
            try Simulation(output: "Result", rule: "a", failure: "Fan", controls: ["Speed"], stages: [])
        }
    }
    @Test func commands() {
        func parse(_ request: String) -> SimulationCommand? {
            SimulationCommand.parse(request, controls: ["Airflow", "Fuel", "Valve opening"], failure: "Compressor")
        }
        #expect(parse("What happens if we double the airflow?") == .multiply(0, 2))
        #expect(parse("Halve the valve opening") == .multiply(2, 0.5))
        #expect(parse("Set fuel to 90 percent") == .set(1, 0.9))
        #expect(parse("What if the compressor fails?") == .failure(true))
        let question = "Show me what happens if that component fails?"
        #expect(
            SimulationCommand.parse(question, controls: [], failure: "Compressor", subject: "compressor")
                == .failure(true))
        #expect(SimulationCommand.parse(question, controls: [], failure: "Compressor", subject: "Fan") == nil)
        #expect(SimulationCommand.parse(question, controls: [], failure: nil, subject: "Fan") == nil)
        #expect(parse("Repair the compressor") == .failure(false))
        #expect(parse("Compare that with normal operation") == .compare)
        #expect(parse("Restore normal operation") == .reset)
        for request in [
            "Double the airflow and open Mail", "Set fuel to 110%", "Set fuel to nan", "What if the computer fails?",
            "Set volume to 20%",
        ] {
            #expect(parse(request) == nil)
        }
        for request in ["Build an interactive simulation of a circuit", "Simulate a pendulum"] {
            #expect(VisualRoute.choose(request, context: .fresh, entry: .chat) == .draw)
            #expect(SpatialProgram.requested(request))
        }
    }
}
