import CoreGraphics
import MorseCore

/// A mark checked against what Morse saw and turned into a place on screen
/// (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md). Never from a
/// number Morse didn't show the model, a pixel outside the picture it sent, an element
/// with no size, or anywhere near a password field.
public struct Placed: Sendable, Equatable {
    public var kind: Mark.Kind
    /// What the mark is drawn around: global points, top-left origin of the main display,
    /// as Accessibility gives them.
    public var rect: CGRect
    public var text: String?

    public init(_ kind: Mark.Kind, _ rect: CGRect, text: String? = nil) {
        self.kind = kind
        self.rect = rect
        self.text = text
    }
}

/// Where marks may go for one turn: the elements and picture of the screen the model saw.
public struct Placement: Sendable {
    /// What a mark becomes.
    public enum Result: Sendable, Equatable {
        case draw(Placed)
        case clear
    }

    /// How close a mark may come to a password field: the room a ring, pointer or label
    /// takes around its target.
    public static let keepAway: CGFloat = 48
    /// The size of the spot around a pixel target.
    public static let spot = CGSize(width: 28, height: 28)

    public let screen: Screen
    /// Every password field's frame, from the same look.
    let secrets: [CGRect]

    public init(screen: Screen) {
        self.screen = screen
        secrets = screen.elements.filter(Self.isSecret).map(\.frame).filter { !$0.isEmpty }
    }

    static func isSecret(_ element: Screen.Element) -> Bool {
        element.role == "SecureTextField" || element.label == "(password field)"
    }

    /// The mark's place, or nil when it mustn't be drawn.
    public func place(_ mark: Mark) -> Result? {
        if mark.kind == .clear { return .clear }
        guard let target = mark.target else { return nil }
        let rect: CGRect
        switch target {
        case .element(let id):
            guard let element = screen.elements.first(where: { $0.id == id }), !Self.isSecret(element) else {
                return nil
            }
            rect = element.frame.standardized
            guard rect.width >= 1, rect.height >= 1, rect.origin.x.isFinite, rect.origin.y.isFinite else { return nil }
            // Inside the window Morse looked at: nothing off in another part of the screen.
            if let window = screen.window, !window.isEmpty {
                guard window.intersects(rect) else { return nil }
            }
        case .pixel(let x, let y):
            // Only with a picture, and only for marks that need no edges to hug.
            guard [.point, .circle, .arrow, .label].contains(mark.kind), let size = screen.pictureSize,
                let window = screen.window, !window.isEmpty, x < size.width, y < size.height
            else { return nil }
            let center = CGPoint(
                x: window.minX + x * window.width / size.width, y: window.minY + y * window.height / size.height)
            rect = CGRect(
                x: center.x - Self.spot.width / 2, y: center.y - Self.spot.height / 2, width: Self.spot.width,
                height: Self.spot.height)
        }
        let reach = rect.insetBy(dx: -Self.keepAway, dy: -Self.keepAway)
        guard !secrets.contains(where: { $0.intersects(reach) }) else { return nil }
        return .draw(Placed(mark.kind, rect, text: mark.text))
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
