import Foundation
import MorseShell
import Testing

@Suite struct VisualTourTests {
    @Test func newLessonRouting() {
        for entry in [VisualRoute.Entry.chat, .shortcut] {
            for request in [
                "Teach me how a jet engine works.", "Can you teach me how an alternator works?",
                "Teach me gravity with a diagram",
            ] {
                #expect(VisualRoute.choose(request, context: .fresh, entry: entry) == .draw)
                #expect(SpatialProgram.requested(request))
            }
            #expect(
                VisualRoute.choose(
                    "Teach me how a fan works and open Mail with a diagram", context: .fresh, entry: entry) == .clarify)
        }
        for request in [
            "Teach me how it works", "Teach me how to use Mail", "Teach me how a fan works without a diagram",
            "Explain this chart",
        ] {
            #expect(!VisualRoute.lessonRequested(request))
        }
    }

    @Test func conversationalInterruptions() {
        for request in [
            "Wait, why doesn't the flame go backwards?", "Hold on, how does this work?",
            "Which part are we looking at and how does it work?", "Pause the lesson. What does that do?",
        ] {
            #expect(VisualRoute.choose(request, context: .drawing, entry: .shortcut) == .explain)
        }
        #expect(VisualRoute.choose("Wait, why is this button on my Mac?", context: .drawing, entry: .chat) != .explain)
        #expect(VisualRoute.choose("Wait, how does it work and open Mail", context: .drawing, entry: .chat) == .clarify)
    }

    @Test func controlsAreScoped() {
        #expect(VisualRoute.choose("Teach me how this works", context: .drawing, entry: .chat) == .explain)
        #expect(VisualRoute.choose("Start the lesson", context: .fresh, entry: .shortcut) == .clarify)
        for text in ["Hold on", "Resume", "Next step", "Previous step", "Keep going", "Repeat that step"] {
            #expect(VisualLesson.Command.parse(text, active: false) == nil)
            #expect(VisualLesson.Command.parse(text, active: true) != nil)
        }
        #expect(VisualLesson.Command.parse("Continue and open Mail", active: true) == nil)
        #expect(VisualLesson.Command.parse("Resume the animation", active: true) == nil)
    }

    @Test func beginAtSelectedPart() {
        var lesson = VisualLesson(revision: UUID(), lines: ["Crank", "Rod", "Piston"], selected: 1)
        let resumed = lesson.seek(.resume, hidden: [])
        #expect(resumed)
        #expect(lesson.index == 1)
        let movedBack = lesson.seek(.previous, hidden: [])
        #expect(movedBack)
        #expect(lesson.index == 0)
        #expect(VisualLesson(revision: UUID(), lines: ["Crank"], selected: 5).index == 0)
    }

    @Test func checkpoints() {
        var lesson = VisualLesson(revision: UUID(), lines: ["Fan", "Compressor", "Turbine", "Outlet"])
        func seek(_ command: VisualLesson.Command, hidden: Set<Int>) -> Bool {
            lesson.seek(command, hidden: hidden)
        }
        #expect(lesson.visibleSteps(hidden: [0, 2]) == [1, 3])
        #expect(seek(.restart, hidden: [0]))
        #expect(lesson.index == 1)
        #expect(seek(.next, hidden: [2]))
        #expect(lesson.index == 3)
        #expect(!seek(.next, hidden: []))
        #expect(seek(.previous, hidden: [2]))
        #expect(lesson.index == 1)
        #expect(seek(.resume, hidden: []))
        #expect(lesson.index == 1)
        #expect(seek(.resume, hidden: [1]))
        #expect(lesson.index == 2)
        #expect(!seek(.restart, hidden: [0, 1, 2, 3]))
    }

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
