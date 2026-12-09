import CoreGraphics
import MorseCore
import MorseLocator

/// A mark checked against what Morse saw and turned into a place on screen
/// (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md,
/// docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md). Never somewhere the `Locator`
/// wasn't sure of, an element with no size, or anywhere near a password field.
public struct Placed: Sendable, Equatable {
    public var kind: Mark.Kind
    /// What the mark is drawn around: global points, top-left origin of the main display,
    /// as Accessibility gives them.
    public var rect: CGRect
    public var text: String?
    /// Things near the target an arrow or label mustn't cover, like the target's own label:
    /// same points as `rect`.
    public var avoid: [CGRect]

    public init(_ kind: Mark.Kind, _ rect: CGRect, text: String? = nil, avoid: [CGRect] = []) {
        self.kind = kind
        self.rect = rect
        self.text = text
        self.avoid = avoid
    }
}

/// Where marks may go for one turn: the elements, picture and text of the screen the
/// model saw, and the locator that finds what each mark names.
public struct Placement: Sendable {
    /// What a mark becomes.
    public enum Result: Sendable, Equatable {
        case draw(Placed)
        case clear
    }

    /// One mark's trip through the locator and the checks, for the debug snapshot.
    public struct Trace: Sendable, Equatable {
        public var mark: Mark
        public var located: Locator.Result
        public var result: Result?
    }

    /// How close a mark may come to a password field: the room a ring, pointer or label
    /// takes around its target.
    public static let keepAway: CGFloat = 48
    /// How far around a target to look for things an arrow mustn't cover.
    static let nearby: CGFloat = 160

    public let scene: Scene
    public let locator: Locator
    /// Every password field's frame, from the same look.
    let secrets: [CGRect]

    public init(scene: Scene, locator: Locator = .standard) {
        self.scene = scene
        self.locator = locator
        secrets = scene.screen.elements.filter(Self.isSecret).map(\.frame).filter { !$0.isEmpty }
    }

    /// Without text read off the picture: Accessibility and spots only.
    public init(screen: Screen, locator: Locator = .standard) {
        self.init(scene: Scene(screen: screen), locator: locator)
    }

    static func isSecret(_ element: Screen.Element) -> Bool {
        element.role == "SecureTextField" || element.label == "(password field)"
    }

    /// The mark's place, or nil when it mustn't be drawn.
    public func place(_ mark: Mark) async -> Result? {
        await trace(mark).result
    }

    /// The mark's place, and how it was found.
    public func trace(_ mark: Mark) async -> Trace {
        if mark.kind == .clear { return Trace(mark: mark, located: .init(), result: .clear) }
        guard let target = mark.target else { return Trace(mark: mark, located: .init(), result: nil) }
        // A spot has no edges to hug: only marks that point.
        if case .pixel = target, ![.point, .circle, .arrow, .label].contains(mark.kind) {
            return Trace(mark: mark, located: .init(), result: nil)
        }
        let located = await locator.locate(target.reference, in: scene)
        guard let found = located.found, let rect = check(found.rect) else {
            return Trace(mark: mark, located: located, result: nil)
        }
        return Trace(
            mark: mark, located: located, result: .draw(Placed(mark.kind, rect, text: mark.text, avoid: avoid(rect))))
    }

    /// A rect a mark may be drawn on: sized, in the window, clear of passwords.
    func check(_ found: CGRect) -> CGRect? {
        let rect = found.standardized
        guard rect.width >= 1, rect.height >= 1, rect.origin.x.isFinite, rect.origin.y.isFinite else { return nil }
        if let window = scene.screen.window, !window.isEmpty {
            guard window.intersects(rect) else { return nil }
        }
        let reach = rect.insetBy(dx: -Self.keepAway, dy: -Self.keepAway)
        guard !secrets.contains(where: { $0.intersects(reach) }) else { return nil }
        return rect
    }

    /// What's near `rect` that an arrow or label shouldn't cover: things beside it, not
    /// what holds it or what it holds.
    func avoid(_ rect: CGRect) -> [CGRect] {
        let area = rect.insetBy(dx: -Self.nearby, dy: -Self.nearby)
        let frames = scene.screen.elements.map { $0.frame.standardized } + scene.lines.map(\.rect)
        return frames.filter { frame in
            frame.width >= 1 && frame.height >= 1 && area.intersects(frame) && !frame.contains(rect)
                && !rect.contains(frame) && !Self.samePlace(frame, rect)
        }
    }

    static func samePlace(_ a: CGRect, _ b: CGRect) -> Bool {
        let overlap = a.intersection(b)
        guard !overlap.isNull else { return false }
        return overlap.width * overlap.height >= 0.6 * min(a.width * a.height, b.width * b.height)
    }

    /// A mark's place after its window moved from `then` to `now`: moved with it, or nil
    /// when the window changed size (its layout may have too) or is gone.
    public static func follow(_ rect: CGRect, from then: CGRect?, to now: CGRect?) -> CGRect? {
        guard let then else { return rect }
        guard let now else { return nil }
        guard abs(now.width - then.width) <= 2, abs(now.height - then.height) <= 2 else { return nil }
        return rect.offsetBy(dx: now.minX - then.minX, dy: now.minY - then.minY)
    }
}
