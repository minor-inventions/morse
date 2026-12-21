import Foundation
import MorseShell
import Testing

@Suite struct VisualTourTests {
    @Test func timing() {
        let start = Date(timeIntervalSince1970: 10)
        let shot = VisualShot(index: 2, line: "Fan: Draws in air.", audioSeconds: 1.875, start: start)
        #expect(shot.index == 2)
        #expect(shot.duration == 1.875)
        #expect(shot.start == start)
        for duration: Double? in [nil, 0, -1, .infinity, .nan] {
            #expect(VisualShot(index: 0, line: "Hello", audioSeconds: duration).duration == 3)
        }
        let long = String(repeating: "air ", count: 80)
        #expect(VisualShot(index: 0, line: long, audioSeconds: nil).duration == 12)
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
