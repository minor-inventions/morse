import MorseShell
import Testing

@Suite struct VisualQualityTests {
    @Test func editsKeepControl() throws {
        for request in [
            "Make the casing transparent", "Make the slider blue", "Show me what happens when the turbine fails",
            "Make the fan red and keep the slider", "Change the control surfaces to blue",
        ] {
            let retained = SpatialQuality.retainedControl("Thrust (%)", request: request)
            #expect(retained == "Thrust (%)")
            #expect(throws: SpatialQuality.control) {
                try SpatialQuality.check(control: "Failure severity (%)", retained: retained, stages: [])
            }
        }
    }

    @Test func controlChanges() {
        for request in [
            "Change the slider to RPM", "Replace the knob with a pressure slider", "Let me control pitch instead",
        ] {
            #expect(SpatialQuality.retainedControl("Thrust (%)", request: request) == nil)
        }
    }

    @Test func calloutNames() throws {
        let labels = try SpatialQuality.check(
            control: "RPM", retained: "rpm", stages: ["Fan: Air enters.", "Turbine: Gas exits."])
        #expect(labels == ["Fan", "Turbine"])
        for invalid in [
            ["No label"], ["Fan: "], [": Empty"], ["Fan: A", "Fan: B"], [String(repeating: "x", count: 25) + ": B"],
        ] {
            #expect(throws: SpatialQuality.stages) {
                try SpatialQuality.check(control: "RPM", retained: nil, stages: invalid)
            }
        }
    }
}
