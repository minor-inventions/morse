import AppKit
import CoreGraphics
import MorseContext
import Testing

@testable import MorseCore
@testable import MorseLocator
@testable import MorseOverlay

/// Marks are only drawn on what Morse actually showed the model, and never near a password.
@Suite struct PlacementTests {
    static let window = CGRect(x: 100, y: 80, width: 800, height: 600)

    static func screen(picture: Data? = nil) -> Screen {
        Screen(
            app: "Pages", window: window,
            elements: [
                Screen.Element(
                    id: 1, role: "Button", label: "Share", frame: CGRect(x: 700, y: 100, width: 60, height: 24)),
                Screen.Element(id: 2, role: "Button", label: "Hidden", frame: .zero),
                Screen.Element(
                    id: 3, role: "StaticText", label: "Elsewhere", frame: CGRect(x: 2000, y: 900, width: 50, height: 20)
                ),
                Screen.Element(
                    id: 4, role: "SecureTextField", label: "(password field)",
                    frame: CGRect(x: 300, y: 400, width: 200, height: 24)),
                Screen.Element(
                    id: 5, role: "Button", label: "Sign in", frame: CGRect(x: 300, y: 440, width: 80, height: 24)),
                Screen.Element(
                    id: 6, role: "StaticText", label: "Total", frame: CGRect(x: 120, y: 600, width: 90, height: 18)),
            ], picture: picture)
    }

    /// A blank JPEG `width` × `height` pixels.
    static func jpeg(width: Int, height: Int) -> Data {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .jpeg, properties: [:])!
    }

    @Test("An element Morse showed is drawn where Accessibility said it is")
    func element() async {
        let placement = Placement(screen: Self.screen())
        #expect(
            await placement.place(Mark(.circle, .element(1)))
                == .draw(Placed(.circle, CGRect(x: 700, y: 100, width: 60, height: 24))))
        guard case .draw(let label) = await placement.place(Mark(.label, .element(6), text: "Here")) else {
            Issue.record("label not drawn")
            return
        }
        #expect(label.rect == CGRect(x: 120, y: 600, width: 90, height: 18) && label.text == "Here")
        #expect(await placement.place(Mark(.clear)) == .clear)
    }

    @Test("A thing named the way it shows on screen is found and drawn on its real frame")
    func described() async {
        let placement = Placement(screen: Self.screen())
        #expect(
            await placement.place(Mark(.circle, .described("Share button", element: nil)))
                == .draw(Placed(.circle, CGRect(x: 700, y: 100, width: 60, height: 24))))
        #expect(await placement.place(Mark(.circle, .described("Print button", element: nil))) == nil)
    }

    @Test(
        "Numbers Morse didn't show, elements with no size, or outside the window draw nothing",
        arguments: [0, 2, 3, 7, 300, Int.max])
    func outOfRange(_ id: Int) async {
        #expect(await Placement(screen: Self.screen()).place(Mark(.point, .element(id))) == nil)
    }

    @Test(
        "A secure role or a redacted label excludes a field and protects the area around it",
        arguments: [("SecureTextField", "Account"), ("TextField", "(password field)")])
    func passwords(role: String, label: String) async throws {
        var screen = Self.screen()
        let index = try #require(screen.elements.firstIndex { $0.id == 4 })
        screen.elements[index].role = role
        screen.elements[index].label = label
        let placement = Placement(screen: screen)
        #expect(!NumberedPicture.elements(of: screen).contains { $0.id == 4 })
        #expect(!placement.scene.elements.contains { $0.id == 4 })
        #expect(await placement.place(Mark(.circle, .element(4))) == nil)
        #expect(await placement.place(Mark(.point, .element(5))) == nil)  // 16 pt under the password field
        #expect(await placement.place(Mark(.point, .described("Sign in", element: nil))) == nil)
        #expect(await placement.place(Mark(.circle, .described(label, element: nil))) == nil)
        #expect(await placement.place(Mark(.point, .pixel(x: 1, y: 1))) == nil)  // no picture anyway
    }

    @Test("v2's pixel spots snap to the thing under them, or draw nothing")
    func pixels() async {
        let picture = Self.jpeg(width: 1600, height: 1200)  // 2 px per point of the 800 × 600 window
        let placement = Placement(screen: Self.screen(picture: picture))
        // On the Share button (points 700–760, 100–124): its frame, not a spot.
        #expect(
            await placement.place(Mark(.point, .pixel(x: 1250, y: 60)))
                == .draw(Placed(.point, CGRect(x: 700, y: 100, width: 60, height: 24))))
        // On nothing, outside the picture: nothing.
        #expect(await placement.place(Mark(.point, .pixel(x: 400, y: 300))) == nil)
        #expect(await placement.place(Mark(.point, .pixel(x: 1600, y: 10))) == nil)
        // A highlight or underline needs edges the brain named.
        #expect(await placement.place(Mark(.highlight, .pixel(x: 1250, y: 60))) == nil)
        // On the button under the password field: no.
        #expect(await placement.place(Mark(.circle, .pixel(x: 480, y: 744))) == nil)
        // The brain is no longer told the picture's size: it shouldn't count pixels.
        #expect(!Self.screen(picture: picture).described.contains("pixels"))
    }

    @Test("Arrows and labels are told what's beside the target, not what holds it")
    func avoid() async {
        var screen = Self.screen()
        screen.elements.append(
            Screen.Element(
                id: 7, role: "StaticText", label: "Share with", frame: CGRect(x: 620, y: 100, width: 70, height: 24)))
        screen.elements.append(
            Screen.Element(id: 8, role: "Toolbar", label: "Tools", frame: CGRect(x: 100, y: 90, width: 800, height: 44))
        )
        let result = await Placement(screen: screen).place(Mark(.arrow, .element(1), text: "here"))
        guard case .draw(let placed) = result else {
            Issue.record("not drawn")
            return
        }
        #expect(placed.avoid == [CGRect(x: 620, y: 100, width: 70, height: 24)])
    }

    @Test("A mark follows its window if it moved, and is dropped if it changed size or went away")
    func follow() {
        let rect = CGRect(x: 10, y: 10, width: 5, height: 5)
        let then = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(Placement.follow(rect, from: then, to: then) == rect)
        #expect(Placement.follow(rect, from: then, to: then.offsetBy(dx: 30, dy: -4)) == rect.offsetBy(dx: 30, dy: -4))
        #expect(Placement.follow(rect, from: then, to: CGRect(x: 0, y: 0, width: 140, height: 100)) == nil)
        #expect(Placement.follow(rect, from: then, to: nil) == nil)
        #expect(Placement.follow(rect, from: nil, to: nil) == rect)
    }
}

/// Accessibility's top-left points to each display's own bottom-left view, across displays.
@Suite struct ScreenGeometryTests {
    /// A 1512 × 982 Retina laptop, with a 1920 × 1080 display at 1x to its right, its top
    /// 200 pt higher, and a 1440 × 900 Retina display above the laptop.
    static let displays = [
        Display(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2),
        Display(frame: CGRect(x: 1512, y: 102, width: 1920, height: 1080), scale: 1),
        Display(frame: CGRect(x: 0, y: 982, width: 1440, height: 900), scale: 2),
    ]

    @Test("On the main display, y flips around its height")
    func main() {
        let rect = CGRect(x: 100, y: 50, width: 60, height: 24)
        #expect(ScreenGeometry.display(for: rect, in: Self.displays) == 0)
        #expect(
            ScreenGeometry.local(rect, on: Self.displays[0], displays: Self.displays)
                == CGRect(x: 100, y: 982 - 74, width: 60, height: 24))
    }

    @Test("On a display to the right, at 1x, higher up")
    func right() {
        // Its top edge is at AX y = 982 - 1182 = -200.
        let rect = CGRect(x: 1600, y: -150, width: 80, height: 30)
        #expect(ScreenGeometry.display(for: rect, in: Self.displays) == 1)
        let local = ScreenGeometry.local(rect, on: Self.displays[1], displays: Self.displays)
        #expect(local == CGRect(x: 88, y: 1080 - 50 - 30, width: 80, height: 30))
    }

    @Test("On a display above the main one, at negative Accessibility y")
    func above() {
        let rect = CGRect(x: 200, y: -800, width: 100, height: 40)
        #expect(ScreenGeometry.display(for: rect, in: Self.displays) == 2)
        let local = ScreenGeometry.local(rect, on: Self.displays[2], displays: Self.displays)
        // Its top is at Accessibility y -900; the rect's bottom is 140 pt below that.
        #expect(local == CGRect(x: 200, y: 760, width: 100, height: 40))
    }

    @Test("Edges land on each display's pixel grid: half points on Retina, whole points at 1x")
    func pixelGrid() {
        let rect = CGRect(x: 100.3, y: 50.2, width: 60.4, height: 24.1)
        let retina = ScreenGeometry.local(rect, on: Self.displays[0], displays: Self.displays)
        for value in [retina.minX, retina.minY, retina.maxX, retina.maxY] {
            #expect((value * 2).rounded() == value * 2)
        }
        let shifted = rect.offsetBy(dx: 1600, dy: -150)
        let plain = ScreenGeometry.local(shifted, on: Self.displays[1], displays: Self.displays)
        for value in [plain.minX, plain.minY, plain.maxX, plain.maxY] { #expect(value.rounded() == value) }
    }

    @Test("Straddling two displays, the mark goes where most of it is; off every display, nowhere")
    func straddle() {
        #expect(ScreenGeometry.display(for: CGRect(x: 1480, y: 100, width: 100, height: 20), in: Self.displays) == 1)
        #expect(ScreenGeometry.display(for: CGRect(x: 1500, y: 100, width: 20, height: 20), in: Self.displays) == 0)
        #expect(ScreenGeometry.display(for: CGRect(x: 5000, y: 5000, width: 20, height: 20), in: Self.displays) == nil)
    }
}
