import CoreGraphics
import Foundation
import Testing

@testable import MorseContext
@testable import MorseCore
@testable import MorseLocator
@testable import MorseOverlay

@Suite struct ScreenFocusTests {
    let window = CGRect(x: -920, y: 230, width: 840, height: 480)
    let field = CGRect(x: -900, y: 240, width: 72, height: 28)

    @Test("Ask excludes Morse’s own windows, including unsent coding reviews")
    func ownWindow() {
        let front = FrontApp(name: "Morse", bundleID: "fyi.savi.morse", pid: getpid())
        #expect(ScreenReader.observe(front, includeSelection: true) == nil)
    }

    @Test("A picture must match the window read through Accessibility, never a sibling or an ambiguous stack")
    func pictureWindow() {
        let second = window.offsetBy(dx: 0, dy: 70)
        let candidates = [second, window.offsetBy(dx: 0.5, dy: -0.5)]
        #expect(ScreenPicture.index(in: candidates, matching: window) == 1)
        #expect(ScreenPicture.index(in: [second], matching: window) == nil)
        #expect(ScreenPicture.index(in: candidates + [window], matching: window) == nil)
        #expect(ScreenPicture.index(in: [window.insetBy(dx: 9, dy: 9)], matching: window) == nil)
        #expect(ScreenPicture.index(in: [.zero], matching: .zero) == nil)
    }

    @Test("This means the smallest control under the pointer, even with pictures off")
    func button() {
        let screen = Screen(
            app: "Editor", window: window,
            elements: [
                .init(id: 1, role: "Group", label: "Form", frame: window),
                .init(id: 2, role: "Button", label: "Save", frame: field),
            ])
        let focused = ScreenFocus.applying(.point(CGPoint(x: -868, y: 260)), to: screen)
        #expect(focused.described.contains("pointed at [2]"))
        #expect(focused.sentPicture == nil)
        #expect(screen.described != focused.described)
    }

    @Test("A selection beats a resting pointer. An intentional circle can point elsewhere")
    func selection() {
        let selected = CGRect(x: -555, y: 352, width: 240, height: 24)
        var screen = Screen(
            app: "Code", window: window,
            elements: [
                .init(id: 1, role: "Button", label: "Save", frame: field)
            ])
        screen.selection = .init(id: 0, role: "UserFocus", label: "total(40, .pickup)", frame: selected)
        let focused = ScreenFocus.applying(.point(CGPoint(x: -862, y: 253)), to: screen)
        #expect(focused.described.contains("selected [2]"))
        #expect(focused.elements.last?.frame == selected)
        #expect(!focused.described.contains("pointed at"))
        let circled = ScreenFocus.applying(.circle(field.insetBy(dx: -5, dy: -5)), to: screen)
        #expect(circled.described.contains("circled"))
        #expect(!circled.described.contains("total(40"))
        let missed = ScreenFocus.applying(.circle(field.offsetBy(dx: 1400, dy: 0)), to: screen)
        #expect(missed.described.contains("selected [2]"))
        screen.elements.append(.init(id: 2, role: "SecureTextField", label: "(password field)", frame: selected))
        #expect(!ScreenFocus.applying(nil, to: screen).described.contains("total(40"))
    }

    @Test("A full window keeps the selection and outlines it only on the model's picture")
    func crowdedSelection() throws {
        let image = try #require(NumberedPicture.jpeg(Self.blank()))
        let label = String(repeating: "x", count: Screen.Limits.characters / Screen.Limits.elements)
        let items = (1...Screen.Limits.elements).map {
            Screen.Element(id: $0, role: "Button", label: label, frame: field)
        }
        var screen = Screen(app: "Code", window: window, elements: items, picture: image)
        screen.selection = .init(id: 0, role: "UserFocus", label: "total(40, .pickup)", frame: field)
        let focused = ScreenFocus.applying(.point(CGPoint(x: -862, y: 253)), to: screen)
        #expect(focused.described.contains("selected ["))
        #expect(focused.elements.last?.label == screen.selection?.label)
        #expect(focused.elements.count <= Screen.Limits.elements && focused.cut)
        #expect(focused.elements.reduce(0) { $0 + $1.label.count } <= Screen.Limits.characters)
        #expect(focused.sentPicture != image && focused.picture == image)
        screen.elements = []
        #expect(ScreenFocus.applying(nil, to: screen).sentPicture != image)
    }

    @Test("An unlabeled region can be marked by its own number, without raw model coordinates")
    func region() async throws {
        let image = try #require(NumberedPicture.jpeg(Self.blank()))
        let screen = Screen(app: "Slides", window: window, picture: image)
        let focus = CGRect(x: -640, y: 410, width: 115, height: 68)
        let focused = ScreenFocus.applying(.circle(focus), to: screen)
        #expect(focused.picture == image)
        #expect(focused.sentPicture != image && focused.sentPictureSize == screen.sentPictureSize)
        #expect(focused.described.contains("circled"))
        let target = try #require(focused.elements.last)
        let placed = await Placement(screen: focused).place(Mark(.circle, .element(target.id)))
        #expect(placed == .draw(Placed(.circle, focus)))
    }

    @Test("No focus outside the window or near a password field")
    func privacy() {
        let screen = Screen(
            app: "Editor", window: window,
            elements: [
                .init(id: 1, role: "SecureTextField", label: "(password field)", frame: field)
            ])
        #expect(ScreenFocus.applying(.point(.zero), to: screen) == screen)
        #expect(ScreenFocus.applying(.circle(field.offsetBy(dx: 0, dy: 35)), to: screen) == screen)
        #expect(ScreenFocus.applying(.circle(window.offsetBy(dx: -10, dy: 0)), to: screen) == screen)
    }

    private static func blank() throws -> CGImage {
        let ctx = try #require(
            CGContext(
                data: nil, width: 420, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try #require(ctx.makeImage())
    }
}
