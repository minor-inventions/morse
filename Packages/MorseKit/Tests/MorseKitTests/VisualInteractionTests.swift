import MorseShell
import MorseVisuals
import Testing

@Suite struct VisualInteractionTests {
    private func parse(_ extras: String) throws -> SpatialProgram {
        try SpatialProgram(
            #"// {"title":"Motion","summary":"Brass hoops turn","control":"Speed","extras":\#(extras)}"#
                + "\nfunction build(){return (t,u,v)=>{}}")
    }

    @Test func independentControls() throws {
        #expect(try parse(#"["Tilt","Spacing"]"#).extras == ["Tilt", "Spacing"])
        #expect(try parse("[]").extras.isEmpty)
        let legacy = try SpatialProgram(
            #"// {"title":"Jet","summary":"Flow","control":"Thrust"}"# + "\nfunction build(){}")
        #expect(legacy.extras.isEmpty)
    }

    @Test func rejectInvalidControls() {
        for invalid in [
            #"["A","B","C"]"#, #"["tilt"," Tilt "]"#, #"["speed"]"#, #"[""]"#, #"["  "]"#, #"["hello\nworld"]"#,
            #"["abcdefghijklmnopqrstuvwxyz123456789"]"#,
        ] {
            #expect(throws: VisualError.self) { try parse(invalid) }
        }
    }
}
