import CoreGraphics
import Testing

@testable import MorseShell

@Suite("Where Morse shows: the notch, the top edge or the bottom")
struct PillPlaceTests {
    static let laptop = PillScreen(
        id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        notch: CGRect(x: 663.5, y: 950, width: 185, height: 32), menuBar: 33)
    static let monitor = PillScreen(
        id: 2, frame: CGRect(x: 1512, y: -200, width: 2560, height: 1440), notch: nil, menuBar: 25)
    static let notch = PillPlace.top(PillHousing(screen: 1, rect: laptop.notch!, camera: true))

    @Test("The face adds depth only under the camera and recedes in full screen")
    func restingTab() {
        let camera = PillHousing(Self.laptop)
        for (desktop, depth) in [(true, 18), (false, 16)] {
            let tab = camera.presented(fullScreen: false, desktop: desktop)
            #expect(tab.idleDepth == CGFloat(depth))
            #expect(
                tab.restingArea == CGRect(x: 663.5, y: 950 - CGFloat(depth), width: 185, height: 33 + CGFloat(depth)))
            let hidden = tab.presented(fullScreen: true, desktop: desktop)
            #expect(hidden == camera)
            #expect(!hidden.restingArea.contains(CGPoint(x: 756, y: 949)))
        }
    }

    @Test("A floating face takes clicks below the menu bar and tucks away in full screen")
    func edgeTarget() {
        let face = PillHousing(Self.monitor).presented(fullScreen: false, desktop: true)
        #expect(face == face.presented(fullScreen: false, desktop: false))
        #expect(face.idleHead == CGPoint(x: 2792, y: 1200.75))
        #expect(face.restingArea.contains(face.idleHead))
        #expect(face.restingArea.height == 16)
        #expect(face.restingArea.width < 22)
        #expect(face.restingArea.maxY < face.rect.minY)
        let edge = face.presented(fullScreen: true, desktop: false)
        #expect(edge.idleDepth == 0)
        #expect(edge.restingArea == CGRect(x: 2742, y: 1238, width: 100, height: 4))
    }

    @Test("Automatic uses a real notch and leaves every other screen the bottom pill")
    func automatic() {
        #expect(PillPosition.automatic.place(on: Self.laptop) == Self.notch)
        #expect(PillPosition.automatic.place(on: Self.monitor) == .bottom)
    }

    @Test("Bottom wins even on a screen with a notch")
    func bottom() {
        #expect(PillPosition.bottom.place(on: Self.laptop) == .bottom)
        #expect(PillPosition.bottom.place(on: Self.monitor) == .bottom)
    }

    @Test("Top uses the notch, or hangs from the middle of the top edge, as deep as the menu bar")
    func top() throws {
        #expect(PillPosition.top.place(on: Self.laptop) == Self.notch)
        guard case .top(let housing) = PillPosition.top.place(on: Self.monitor) else {
            Issue.record("expected the top edge")
            return
        }
        #expect(!housing.camera)
        #expect(housing.screen == 2)
        #expect(housing.rect.midX == Self.monitor.frame.midX)
        #expect(housing.rect.maxY == Self.monitor.frame.maxY)
        #expect(housing.rect.height == 25)
    }

    @Test("A hidden menu bar still leaves room for the bars")
    func hiddenMenuBar() {
        let screen = PillScreen(id: 3, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), notch: nil, menuBar: 0)
        guard case .top(let housing) = PillPosition.top.place(on: screen) else {
            Issue.record("expected the top edge")
            return
        }
        #expect(housing.rect.height == PillHousing.leastHeight)
    }

    @Test("Idle, it follows the screen you're on")
    func follows() {
        var placement = PillPlacement()
        #expect(
            placement.update(.automatic, on: Self.laptop, of: [Self.laptop, Self.monitor], busy: false) == Self.notch)
        #expect(
            placement.update(.automatic, on: Self.monitor, of: [Self.laptop, Self.monitor], busy: false) == .bottom)
    }

    @Test("A take stays where it began, whatever screen or setting changes, then moves")
    func holds() {
        var placement = PillPlacement()
        let both = [Self.laptop, Self.monitor]
        #expect(placement.update(.automatic, on: Self.laptop, of: both, busy: true) == Self.notch)
        #expect(placement.update(.automatic, on: Self.monitor, of: both, busy: true) == Self.notch)
        #expect(placement.update(.bottom, on: Self.monitor, of: both, busy: true) == Self.notch)
        #expect(placement.update(.bottom, on: Self.monitor, of: both, busy: false) == .bottom)
        #expect(placement.update(.automatic, on: Self.monitor, of: both, busy: true) == .bottom)
        #expect(placement.update(.automatic, on: Self.laptop, of: both, busy: true) == .bottom)
    }

    @Test("Closing the lid mid-take moves it to a screen that's still there")
    func lostScreen() {
        var placement = PillPlacement()
        _ = placement.update(.automatic, on: Self.laptop, of: [Self.laptop, Self.monitor], busy: true)
        #expect(placement.update(.automatic, on: Self.monitor, of: [Self.monitor], busy: true) == .bottom)
    }

    @Test("Mid-take, a screen that moves or changes resolution takes the notch with it")
    func movedScreen() {
        var placement = PillPlacement()
        _ = placement.update(.automatic, on: Self.laptop, of: [Self.laptop, Self.monitor], busy: true)
        let moved = PillScreen(
            id: 1, frame: CGRect(x: 100, y: 0, width: 1800, height: 1169),
            notch: CGRect(x: 890, y: 1131, width: 220, height: 38), menuBar: 39)
        #expect(
            placement.update(.automatic, on: Self.monitor, of: [moved, Self.monitor], busy: true)
                == .top(PillHousing(screen: 1, rect: moved.notch!, camera: true)))
    }

    @Test(
        "Every state has a face in the notch, and only something under way keeps its screen",
        arguments: [
            (Pill.idle, .resting, false), (.locked("Terminal"), .locked("Terminal", explains: false), false),
            (.hint("⌥Space"), .hint("⌥Space"), false), (.problem(.noSound), .problem(.noSound), false),
            (.download(.preparing), .download(.preparing), false), (.listening, .listening, true),
            (.handsFree, .handsFree(finish: false), true), (.working, .working, true),
            (.cleaning("Groq"), .cleaning("Groq"), true),
            (.copied("Hi", revision: true), .copied("Hi", revision: true), true),
            (.assistant(.working("Clicking")), .assistant(.working("Clicking")), true),
            (.chat(.ready), .chat(.chat(.ready)), true),
        ] as [(Pill, NotchFace, Bool)])
    func faces(pill: Pill, face: NotchFace, holds: Bool) {
        var stage = PillStage()
        _ = stage.show(pill)
        #expect(NotchFace(stage) == face)
        #expect(face.holdsPlace == holds)
    }

    @Test("Without a camera to sit beside, the lock stays off the menu bar until the pointer asks")
    func lock() {
        var stage = PillStage()
        _ = stage.show(.locked("Terminal"))
        #expect(NotchFace(stage).opens)
        #expect(NotchFace(stage, camera: false) == .resting)
        _ = stage.hover(true)
        #expect(NotchFace(stage, camera: false) == .locked("Terminal", explains: true))
        #expect(!NotchFace(stage).opens)
    }

    @Test("The conversation stays up over whatever happens while it's open")
    func chat() {
        var stage = PillStage()
        for pill in [Pill.assistant(.working("Clicking")), .problem(.noSound), .chat(.listening)] {
            _ = stage.show(pill)
            #expect(NotchFace(stage, chat: true) == .chat(pill))
        }
    }

    @Test("Hovering offers the click, explains the lock and finishes hands-free; a paste shows for a moment")
    func moments() {
        var stage = PillStage()
        _ = stage.hover(true)
        #expect(NotchFace(stage) == .offer)
        _ = stage.show(.locked(nil))
        _ = stage.hover(true)
        #expect(NotchFace(stage) == .locked(nil, explains: true))
        _ = stage.show(.working)
        _ = stage.show(.idle, landed: true)
        #expect(NotchFace(stage) == .pasted)
        _ = stage.settle()
        #expect(NotchFace(stage) == .resting)
        _ = stage.show(.handsFree)
        _ = stage.hover(true)
        #expect(NotchFace(stage) == .handsFree(finish: true))
    }
}
