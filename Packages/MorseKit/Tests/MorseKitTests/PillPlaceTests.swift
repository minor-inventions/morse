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
    static let notch = PillPlace.top(
        PillHousing(screen: 1, rect: CGRect(x: 663.5, y: 949, width: 185, height: 33), cutout: 32, camera: true))

    @Test("At rest he shows beside the camera, never below it, and recedes in full screen")
    func resting() {
        let camera = PillHousing(Self.laptop)
        #expect(!camera.out)
        #expect(camera.restingArea == CGRect(x: 663.5, y: 949, width: 185, height: 34))
        let out = camera.presented(fullScreen: false)
        #expect(out.out)
        #expect(out.restingArea == CGRect(x: 607.5, y: 949, width: 297, height: 34))
        #expect(out.restingArea.contains(out.idleHead))
        #expect(out.presented(fullScreen: true) == camera)
        #expect(camera.presented(fullScreen: false, out: false) == camera)
    }

    @Test("At rest his window holds what he draws and what takes clicks, and nothing below; it spreads for the glass")
    func window() {
        let out = PillHousing(Self.laptop).presented(fullScreen: false), room = CGSize(width: 720, height: 640)
        let small = out.window(spread: false, room: room), large = out.window(spread: true, room: room)
        #expect(small.minX <= out.restingArea.minX - out.shoulder && small.maxX >= out.restingArea.maxX + out.shoulder)
        #expect(small.minY <= out.rect.minY && small.minY >= out.rect.minY - 4)
        #expect(small.width == 346)
        #expect(large == CGRect(x: 396, y: 309, width: 720, height: 673))
        // The same top and middle, so what's drawn stays put as it changes size.
        #expect(small.maxY == large.maxY && small.midX == large.midX)
        #expect((small.minX - large.minX).truncatingRemainder(dividingBy: 1) == 0)
    }

    @Test("Sliding to a screen with a smaller notch, the window holds the old form too until it has settled")
    func room() {
        let wide = PillHousing(Self.laptop).presented(fullScreen: false)
        let narrow = PillHousing(Self.monitor).presented(fullScreen: false), size = CGSize(width: 720, height: 640)
        var room = NotchRoom()
        room.fit(wide, glass: false, visible: false, showing: true, at: 0, settle: 1)
        #expect(!room.spread && room.gathersAt == nil)
        room.fit(narrow, glass: false, visible: true, showing: true, at: 5, settle: 1)
        #expect(narrow.window(spread: room.spread, room: size).width >= wide.window(spread: false, room: size).width)
        #expect(room.gathersAt == 6)
        // Placed again meanwhile: it still gathers on time. Coming out or going in isn't a slide.
        room.fit(narrow, glass: false, visible: true, showing: true, at: 5.5, settle: 1)
        #expect(room.gathersAt == 6)
        room.gather()
        room.fit(
            narrow.presented(fullScreen: false, out: false), glass: false, visible: true, showing: true, at: 7,
            settle: 1)
        #expect(!room.spread && room.gathersAt == nil)
    }

    @Test("Tucked away it waits spread, so the key opens it at once; his face alone brings it out small")
    func tucked() {
        let camera = PillHousing(Self.laptop)
        var room = NotchRoom()
        room.fit(camera, glass: false, visible: false, showing: false, at: 0, settle: 1)
        #expect(room.spread)
        room.fit(camera, glass: true, visible: false, showing: true, at: 1, settle: 1)
        #expect(room.spread)
        room.fit(camera, glass: false, visible: false, showing: true, at: 2, settle: 1)
        #expect(!room.spread && room.gathersAt == nil)
        // On his way back in it stays small, and spreads once it's off the screen.
        room.fit(camera, glass: false, visible: true, showing: false, at: 3, settle: 1)
        #expect(!room.spread)
        room.fit(camera, glass: false, visible: false, showing: false, at: 4, settle: 1)
        #expect(room.spread && room.gathersAt == nil)
    }

    @Test("The window spreads with the glass, and gathers only once the glass has been gone a while")
    func glass() {
        let camera = PillHousing(Self.laptop).presented(fullScreen: false)
        var room = NotchRoom()
        room.fit(camera, glass: true, visible: true, showing: true, at: 0, settle: 1)
        #expect(room.spread && room.gathersAt == nil)
        room.fit(camera, glass: false, visible: true, showing: true, at: 2, settle: 1)
        #expect(room.spread && room.gathersAt == 3)
        room.fit(camera, glass: true, visible: true, showing: true, at: 2.5, settle: 1)
        #expect(room.spread && room.gathersAt == nil)
    }

    @Test("Its corners are the notch's own, at any display scaling", arguments: [(32.0, 10.6, 5.2), (28.1, 9.3, 4.6)])
    func corners(height: Double, corner: Double, shoulder: Double) {
        let notch = PillHousing(screen: 1, rect: CGRect(x: 0, y: 0, width: 185, height: height), camera: true)
        #expect(abs(notch.corner - corner) < 0.2)
        #expect(abs(notch.shoulder - shoulder) < 0.2)
    }

    @Test("A pointer right below the camera brings him out, and he holds on until it leaves")
    func near() {
        let camera = PillHousing(Self.laptop)
        #expect(camera.isNear(CGPoint(x: 756, y: 870), already: false))
        // Farther below, on the camera, or over his face: he stays out, but none brings him out.
        for hold in [CGPoint(x: 756, y: 850), CGPoint(x: 756, y: 960), camera.idleHead] {
            #expect(!camera.isNear(hold, already: false))
            #expect(camera.isNear(hold, already: true))
        }
        // Too far below, and along the menu bar past his face.
        for gone in [CGPoint(x: 756, y: 828), CGPoint(x: 910, y: 960), CGPoint(x: 600, y: 960)] {
            #expect(!camera.isNear(gone, already: true))
        }
    }

    @Test("Without a camera he comes out of the menu bar the same way, and leaves its clicks alone until then")
    func edgeTarget() {
        let screen = PillHousing(Self.monitor)
        let tucked = screen.presented(fullScreen: false, out: false)
        #expect(!tucked.out)
        #expect(tucked.restingArea == CGRect(x: 2742, y: 1238, width: 100, height: 4))
        #expect(screen.presented(fullScreen: true) == tucked)
        let below = CGPoint(x: screen.rect.midX, y: screen.rect.minY - 40)
        #expect(screen.isNear(below, already: false))
        #expect(!screen.isNear(CGPoint(x: below.x, y: screen.rect.midY), already: false))
        let out = screen.presented(fullScreen: false)
        #expect(out.out)
        #expect(out.restingArea == CGRect(x: 2686, y: 1215, width: 212, height: 26))
        #expect(out.restingArea.contains(out.idleHead))
    }

    @Test(
        "He's as deep as the menu bar on every kind of screen",
        arguments: [(32, 33), (40, 48), (nil, 30)] as [(CGFloat?, CGFloat)])
    func menuBarDepth(cutout: CGFloat?, menuBar: CGFloat) throws {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 993)
        let notch = cutout.map { CGRect(x: 726, y: 993 - $0, width: 60, height: $0) }
        guard
            case .top(let housing) = PillPosition.top.place(
                on: PillScreen(id: 1, frame: frame, notch: notch, menuBar: menuBar))
        else {
            Issue.record("expected the top")
            return
        }
        #expect(housing.rect.height == menuBar)
        #expect(housing.rect.maxY == frame.maxY)
        #expect(housing.cutout == cutout ?? menuBar)
        // Hidden, the menu bar has no height: the camera's own depth is what's left.
        let hidden = PillHousing(PillScreen(id: 1, frame: frame, notch: notch, menuBar: 0))
        #expect(hidden.rect.height == cutout ?? PillHousing.leastHeight)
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
                == .top(
                    PillHousing(
                        screen: 1, rect: CGRect(x: 890, y: 1130, width: 220, height: 39), cutout: 38, camera: true)))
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
            (.meeting(.init(.writing, opened: true)), .meeting(.init(.writing, opened: true)), false),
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
