import Foundation
import MorseShell
import Testing

@Suite struct VisualTourTests {
    @Test func timing() {
        let start = Date(timeIntervalSince1970: 10)
        let shot = VisualShot(index: 2, line: "Fan: Draws in air.", start: start)
        #expect(shot.index == 2)
        #expect(shot.duration == 3)
        #expect(shot.start == start)
        let medium = String(repeating: "air ", count: 15)
        #expect(VisualShot(index: 0, line: medium).duration > shot.duration)
        let long = String(repeating: "air ", count: 80)
        #expect(VisualShot(index: 0, line: long).duration == 12)
    }

    @Test func walkthroughCommands() {
        for text in [
            "Can you give me a guided tour?", "Walk me through this.", "Narrate this",
            "Please play the walkthrough", "Explain this step by step",
        ] {
            #expect(VisualPlayback.parse(text, control: nil) == .walkthrough(slow: false))
        }
        #expect(VisualPlayback.parse("Stop the tour.", control: nil) == .overview)
        #expect(VisualPlayback.parse("Stop the tour and open Mail", control: nil) == nil)
        #expect(VisualPlayback.parse("Give me a guided tour of Paris", control: nil) == nil)
    }
}
