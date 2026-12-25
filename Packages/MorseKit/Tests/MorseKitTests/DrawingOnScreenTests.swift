import Foundation
import ImageIO
import MorseShell
import MorseVisuals
import Testing

@Suite struct DrawingOnScreenTests {
    private let shown = UUID()
    private let asked = DrawingOnScreen(revision: UUID(), part: 1, inputs: [35, 0.5, 0], cue: UUID())

    private func diagram() throws -> VisualAttachment {
        try VisualAttachment(
            flow: VisualFixture.decode(VisualFixture.drawing), provider: "Test", model: "scripted")
    }

    private func spatial() throws -> VisualAttachment {
        let preview = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(preview, "public.jpeg" as CFString, 1, nil))
        let context = try #require(
            CGContext(
                data: nil, width: 480, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        CGImageDestinationAddImage(target, try #require(context.makeImage()), nil)
        try #require(CGImageDestinationFinalize(target))
        let flow = try Flow.generated(
            title: "Gear", summary: "It rotates.", control: "RPM", source: "function build(){}",
            preview: preview as Data, stages: ["Gear: Rotates."])
        return VisualAttachment(flow: flow, provider: "Test", model: "scripted")
    }

    @Test func improvesADrawingNobodyIsUsing() throws {
        for drawing in try [diagram(), spatial()] {
            let open = DrawingOnScreen(revision: drawing.flow.revision, cue: shown)
            #expect(open.mayImprove(drawing, since: shown))
            #expect(DrawingOnScreen(revision: nil, cue: shown).mayImprove(drawing, since: shown))
        }
    }

    @Test func anOpenQuestionKeepsItsDrawing() throws {
        for drawing in try [diagram(), spatial()] {
            var screen = DrawingOnScreen(revision: drawing.flow.revision, cue: shown, asking: true)
            #expect(!screen.mayImprove(drawing, since: shown))
            screen.asking = false
            #expect(screen.mayImprove(drawing, since: shown))
        }
    }

    @Test func aLessonKeepsItsDrawing() throws {
        let drawing = try diagram()
        let screen = DrawingOnScreen(revision: drawing.flow.revision, cue: shown, inLesson: true)
        #expect(!screen.mayImprove(drawing, since: shown))
    }

    /// The window keeps showing the picture, so history has to keep the drawing under it.
    @Test func aPictureOverTheDrawingKeepsIt() throws {
        let drawing = try diagram()
        let screen = DrawingOnScreen(revision: drawing.flow.revision, cue: shown, illustrated: true)
        #expect(!screen.mayImprove(drawing, since: shown))
    }

    @Test func usingAnotherDrawingDoesNotHoldThisOne() throws {
        let drawing = try diagram()
        let screen = DrawingOnScreen(
            revision: UUID(), cue: shown, asking: true, inLesson: true, illustrated: true)
        #expect(screen.mayImprove(drawing, since: shown))
    }

    @Test func onlyA3DSceneIsHeldByTurningIt() throws {
        let flat = try diagram(), solid = try spatial()
        #expect(DrawingOnScreen(revision: flat.flow.revision, cue: UUID()).mayImprove(flat, since: shown))
        #expect(!DrawingOnScreen(revision: solid.flow.revision, cue: UUID()).mayImprove(solid, since: shown))
    }

    @Test func movingTheViewKeepsTheAnswer() {
        #expect(asked.stillAnswers(asked))
        var turned = asked
        turned.cue = UUID()
        #expect(turned.stillAnswers(asked))
    }

    /// Everything here also touches the drawing, so each change comes with a new cue.
    @Test func anythingTheAnswerWasAboutChangingDropsIt() {
        let changes: [(String, (inout DrawingOnScreen) -> Void)] = [
            ("another part", { $0.part = 2 }),
            ("no part", { $0.part = nil }),
            ("another drawing", { $0.revision = UUID() }),
            ("closed, or the chat cleared", { $0.revision = nil }),
            ("a slider", { $0.inputs[0] = 80 }),
            ("a walkthrough step", { $0.touring = true }),
        ]
        for (name, change) in changes {
            var now = asked
            now.cue = UUID()
            change(&now)
            #expect(!now.stillAnswers(asked), "\(name)")
        }
        let nothing = DrawingOnScreen(revision: nil, cue: shown)
        #expect(!nothing.stillAnswers(nothing))
    }
}
