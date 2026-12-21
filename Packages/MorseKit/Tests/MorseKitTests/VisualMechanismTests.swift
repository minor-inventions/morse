import Foundation
import MorseVisuals
import Testing

@testable import MorseShell

@Suite struct VisualMechanismTests {
    @Test func fullCycle() {
        for deg in 0...360 {
            let angle = Double(deg) * Double.pi / 180
            let pin = Mechanism.crank(angle, radius: 74, length: 260)
            #expect(abs(hypot(pin.piston - pin.x, pin.y) - 260) < 1e-8)
            #expect((186...334).contains(pin.piston))
            let teeth = [12.0, 37, 18, 22], angles = Mechanism.gears(angle, teeth: teeth)
            for i in 1..<4 {
                let contact = -angles[i - 1] * teeth[i - 1] + (Double.pi - angles[i]) * teeth[i]
                #expect(abs(contact - Double.pi) < 1e-8)
            }
        }
        #expect(abs(Mechanism.spring(seconds: .pi, mass: 1, stiffness: 1) + 1) < 1e-8)
    }
    @Test func constraints() throws {
        for bad in [
            #""kind":"gears","values":[0,20]"#, #""kind":"crank","values":[240,80]"#,
            #""kind":"spring","values":[0,10]"#, #""kind":"assembly","parts":[]"#,
        ] {
            #expect(throws: VisualError.self) {
                try VisualFixture.decode("{\"title\":\"A\",\"summary\":\"B\"," + bad + "}")
            }
        }
        let flow = try VisualFixture.decode(
            #"{"title":"A","summary":"B","kind":"assembly","parts":[{"shape":"rotor","radius":1,"label":"A"},{"shape":"gear","radius":1,"label":"B"}]}"#
        )
        #expect(flow.scene?.renderer == .spatial)
        #expect(try JSONDecoder().decode(Flow.self, from: JSONEncoder().encode(flow)) == flow)
    }
}
