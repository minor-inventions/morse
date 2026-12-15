import AppKit
import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseLocator
@testable import MorseModels
@testable import MorseOverlay

/// The locator finds what the brain named, exactly, or says it isn't sure
/// (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md).
@Suite struct LocatorTests {
    private let scratch = TestFolder()

    static let window = CGRect(x: 100, y: 100, width: 800, height: 500)

    static func element(_ id: Int, _ role: String, _ label: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 80)
        -> Screen.Element
    {
        Screen.Element(id: id, role: role, label: label, frame: CGRect(x: x, y: y, width: w, height: 24))
    }

    static let screen = Screen(
        app: "Pages", window: window,
        elements: [
            element(1, "Button", "Share", 600, 110),
            element(2, "Button", "Export… — Export the document", 690, 110),
            element(3, "Button", "Save", 780, 110),
            element(4, "StaticText", "Export settings", 400, 200, 160),
            element(5, "PopUpButton", "Format: PDF", 400, 240, 160),
            element(6, "CheckBox", "Include comments", 400, 280, 160),
            element(7, "Button", "Delete draft", 120, 560, 100),
        ])

    func locate(_ reference: Reference, _ screen: Screen = screen) async -> Located? {
        await Locator.standard.locate(reference, in: Scene(screen: screen)).found
    }

    @Test("Words are folded: case, accents, ellipses and apostrophes don't matter")
    func words() {
        #expect(Matching.words("Export…") == ["export"])
        #expect(Matching.words("Don't Save") == ["dont", "save"])
        #expect(Matching.words("Café — Résumé.pdf") == ["cafe", "resume", "pdf"])
        let query = Matching.Query("the Export button")
        #expect(query.all == ["the", "export", "button"])
        #expect(query.name == ["export"])
        #expect(query.kinds == [.button])
    }

    @Test("A misread letter still matches; a different word doesn't")
    func misreads() {
        #expect(Matching.same("permision", "permission"))
        #expect(Matching.same("denled", "denied"))
        #expect(Matching.same("settlng5", "settings"))  // two misreads in eight letters
        #expect(!Matching.same("s3ttlng5", "settings"))
        #expect(!Matching.same("save", "sale"))  // short words must be exact
        #expect(!Matching.same("export", "import"))
    }

    @Test("A control named by its label and kind lands on its exact frame")
    func byName() async throws {
        let found = try #require(await locate(Reference("Export button")))
        #expect(found.rect == Self.screen.elements[1].frame && found.resolver == "elements")
        #expect(found.confidence >= 0.9)
        #expect(await locate(Reference("Export"))?.rect == Self.screen.elements[1].frame)
        #expect(await locate(Reference("the Include comments checkbox"))?.rect == Self.screen.elements[5].frame)
        #expect(await locate(Reference("Format menu"))?.rect == Self.screen.elements[4].frame)
    }

    @Test("Something that isn't there draws nothing")
    func missing() async {
        #expect(await locate(Reference("Print button")) == nil)
        #expect(await locate(Reference("the blue icon in the corner")) == nil)
        #expect(await locate(Reference("")) == nil)
    }

    @Test("Two things that fit equally well: neither, unless the brain gave the number")
    func ambiguous() async throws {
        var screen = Self.screen
        screen.elements.append(Self.element(8, "Button", "Save", 120, 520))
        #expect(await locate(Reference("Save button"), screen) == nil)
        let numbered = try #require(await locate(Reference("Save button", element: 8), screen))
        #expect(numbered.rect == screen.elements[7].frame)
    }

    @Test("A number that disagrees with the description loses to the description")
    func numberDisagrees() async {
        #expect(await locate(Reference("Share button", element: 2))?.rect == Self.screen.elements[0].frame)
    }

    @Test("A bare number from v2 is trusted, if Morse showed it")
    func bareNumber() async {
        #expect(await locate(Reference(element: 3))?.rect == Self.screen.elements[2].frame)
        #expect(await locate(Reference(element: 99)) == nil)
    }

    @Test(
        "Text Accessibility didn't place is found by reading the picture, just the words named",
        .needsRealMac("Vision's accurate text reading fails on a virtual GPU"))
    func readsThePicture() async throws {
        let lines = [
            "$ git push origin main", "error: Permission denied (publickey).",
            "fatal: Could not read from remote repository.",
        ]
        let screen = Screen(app: "Terminal", window: Self.window, picture: Self.picture(lines, size: Self.window.size))
        let scene = await Scene.prepare(screen)
        #expect(scene.lines.count >= 3)
        let result = await Locator.standard.locate(Reference("Permission denied"), in: scene)
        let found = try #require(result.found)
        #expect(found.resolver == "text")
        // Just "Permission denied", on the second line, inside the window.
        let line = try #require(scene.lines.first { $0.text.contains("Permission") })
        #expect(line.rect.contains(CGPoint(x: found.rect.midX, y: found.rect.midY)))
        #expect(found.rect.width < line.rect.width * 0.7)
        #expect(Self.window.contains(found.rect))
        // A whole line by its words; a line that isn't there, nothing.
        #expect(
            await Locator.standard.locate(Reference("Could not read from remote repository"), in: scene).found != nil)
        #expect(await Locator.standard.locate(Reference("Connection refused"), in: scene).found == nil)
    }

    @Test(
        "A few words inside a big text element, with its number: the line, not the whole element",
        .needsRealMac("Vision's accurate text reading fails on a virtual GPU"))
    func numberOfAContainer() async throws {
        let lines = ["$ git push origin main", "error: Permission denied (publickey)."]
        let text = Screen.Element(
            id: 1, role: "TextArea", label: lines.joined(separator: " "),
            frame: Self.window.insetBy(dx: 10, dy: 10))
        let screen = Screen(
            app: "Terminal", window: Self.window, elements: [text], picture: Self.picture(lines, size: Self.window.size)
        )
        let scene = await Scene.prepare(screen)
        let found = try #require(
            await Locator.standard.locate(Reference("git push origin main", element: 1), in: scene).found)
        #expect(found.resolver == "text")
        #expect(found.rect.height < 40)
    }

    @Test("Set-of-Mark: only controls get a number on the copy that's sent")
    func numbered() throws {
        var screen = Self.screen
        screen.picture = Self.picture([], size: Self.window.size)
        #expect(NumberedPicture.elements(of: screen).map(\.id) == [1, 2, 3, 5, 6, 7])
        let data = try #require(NumberedPicture.draw(screen))
        let image = try #require(NSBitmapImageRep(data: data))
        #expect(image.pixelsWide == 1600 && image.pixelsHigh == 1000)
        screen.numbered = data
        #expect(screen.sentPicture == data)
        #expect(screen.described.contains("number is drawn"))
    }

    @Test(
        "Text is read off the full-size picture, not the brain's smaller copy",
        .needsRealMac("Vision's accurate text reading fails on a virtual GPU"))
    func readsTheFullPicture() async {
        var screen = Self.screen
        screen.picture = Self.picture(["Export settings"], size: Self.window.size)
        screen.shrinkForBrain(longestSide: 800)
        let scene = await Scene.prepare(screen)
        #expect(scene.lines.contains { $0.text.contains("Export settings") })
    }

    @Test("The brain gets a smaller copy; a spot in it lands where it points, and the locator keeps the full picture")
    func smallerForTheBrain() async throws {
        var screen = Self.screen
        screen.picture = Self.picture(["Export settings"], size: Self.window.size)
        screen.shrinkForBrain(longestSide: 800)
        #expect(screen.pictureSize == CGSize(width: 1600, height: 1000))
        #expect(screen.sentPictureSize == CGSize(width: 800, height: 500))
        #expect(AssistantPrompt.picture(Question(text: "what's this", screen: screen)) == screen.forBrain)
        // "Save", at 680–760 × 10–34 in the window: in the 800-pixel copy, the same numbers.
        let found = try #require(await locate(Reference(pixel: CGPoint(x: 720, y: 22)), screen))
        #expect(found.rect == Self.screen.elements[2].frame)
        // With Set-of-Mark on, the numbered copy goes as drawn: shrunk, its tags couldn't be read.
        screen.numbered = NumberedPicture.draw(screen)
        screen.shrinkForBrain(longestSide: 800)
        #expect(screen.forBrain == nil && screen.sentPicture == screen.numbered)
    }

    @Test(
        "The debug snapshot keeps the picture, the boxes, every guess and only marks that reached the screen; the newest turns"
    )
    func debugSnapshot() async throws {
        let folder = scratch.url
        var screen = Self.screen
        screen.picture = Self.picture(["Export settings"], size: Self.window.size)
        let log = PointingLog()
        log.screen(screen)
        let placement = Placement(screen: screen)
        log.add(await placement.trace(Mark(.circle, .described("Export button", element: nil))), sentence: 1)
        log.add(await placement.trace(Mark(.circle, .described("Print button", element: nil))), sentence: 1)
        // Found, but its sentence was over before it could be drawn.
        log.add(await placement.trace(Mark(.circle, .described("Share button", element: nil))), sentence: 2)
        log.shown(1)
        let first = try #require(
            await DebugSnapshot.write(log, to: folder, keep: 2, now: Date(timeIntervalSince1970: 1)))
        let names = try FileManager.default.contentsOfDirectory(atPath: first.path).sorted()
        #expect(names == ["boxes.png", "picture.jpg", "snapshot.json"])
        // The brain's smaller copy is kept beside it: pixel spots are in its pixels.
        var shrunk = screen
        shrunk.shrinkForBrain(longestSide: 800)
        let withCopy = PointingLog()
        withCopy.screen(shrunk)
        let second = try #require(
            await DebugSnapshot.write(withCopy, to: folder, keep: 9, now: Date(timeIntervalSince1970: 0.5)))
        #expect(FileManager.default.fileExists(atPath: second.appending(path: "sent.jpg").path))
        try FileManager.default.removeItem(at: second)
        let record = try JSONDecoder().decode(
            DebugSnapshot.Record.self, from: Data(contentsOf: first.appending(path: "snapshot.json")))
        #expect(record.references.map(\.description) == ["Export button", "Print button", "Share button"])
        #expect(record.references[0].drawn?.rect == Self.screen.elements[1].frame)
        #expect(record.references[1].drawn == nil)
        #expect(record.references[2].drawn == nil)
        #expect(record.references[2].tried.first?.frame.rect == Self.screen.elements[0].frame)
        #expect(record.elements.count == 7)
        for second in 2...4 {
            _ = await DebugSnapshot.write(log, to: folder, keep: 2, now: Date(timeIntervalSince1970: Double(second)))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
    }

    /// Black text on white, one line per 40 pt, at 2 pixels a point, as JPEG.
    static func picture(_ lines: [String], size: CGSize) -> Data {
        let width = Int(size.width * 2)
        let height = Int(size.height * 2)
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Menlo" as CFString, 28, nil)
        for (index, text) in lines.enumerated() {
            let string = NSAttributedString(
                string: text,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
                ])
            context.textPosition = CGPoint(x: 40, y: CGFloat(height) - 80 - CGFloat(index) * 80)
            CTLineDraw(CTLineCreateWithAttributedString(string), context)
        }
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .jpeg, properties: [:])!
    }
}

/// Arrows and labels come from clear space and never cover their target.
@Suite struct ArrowGeometryTests {
    static let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)

    @Test("A label beside the target turns the arrow away from it")
    func avoidsTheLabel() {
        // A checkbox on the right half; its label to its left, where the arrow would come from.
        let target = CGRect(x: 600, y: 400, width: 20, height: 20)
        let label = CGRect(x: 480, y: 400, width: 110, height: 20)
        let plain = ArrowGeometry.plan(to: target, length: 96, avoid: [], bounds: Self.bounds)
        #expect(plain.out == CGVector(dx: -1, dy: 0))
        let plan = ArrowGeometry.plan(to: target, length: 96, avoid: [label], bounds: Self.bounds)
        #expect(plan.out != CGVector(dx: -1, dy: 0))
        #expect(ArrowGeometry.covered(plan, avoid: [label]) == 0)
    }

    @Test("Near a display's edge, the arrow and its words stay on screen and off the target")
    func edges() {
        let target = CGRect(x: 960, y: 770, width: 30, height: 20)
        let plan = ArrowGeometry.plan(
            to: target, length: 96, capsule: CGSize(width: 120, height: 28), avoid: [], bounds: Self.bounds)
        let capsule = try! #require(plan.capsule)
        #expect(Self.bounds.contains(capsule))
        #expect(!capsule.intersects(target))
        #expect(!target.contains(plan.tail))
        // The tip stops short of the target.
        #expect(!target.contains(plan.tip))
    }

    @Test("A label goes where there's room: left when the right is taken")
    func labelSide() {
        let target = CGRect(x: 400, y: 400, width: 60, height: 24)
        let size = CGSize(width: 100, height: 28)
        #expect(ArrowGeometry.label(size, beside: target, avoid: [], bounds: Self.bounds).minX > target.maxX)
        let taken = CGRect(x: 470, y: 390, width: 200, height: 44)
        let moved = ArrowGeometry.label(size, beside: target, avoid: [taken], bounds: Self.bounds)
        #expect(moved.maxX < target.minX)
    }
}
