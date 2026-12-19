import CoreGraphics

/// A mark checked against what Morse saw and turned into a place on screen. Never an element
/// with no size, outside its window, or anywhere near a password field.
public struct Placed: Sendable, Equatable {
    /// Only Guide adds a face to a circle. Confirmation rings remain unadorned.
    public var assisted = false
    /// A picture spot names its centre exactly. For a named control keep the
    /// label clear even when disambiguating it from an adjacent control.
    public enum Aim: Sendable, Equatable { case control, precise, pixel }
    public var aim: Aim = .control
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

/// Where marks may go: inside the window they belong to, away from password fields, and
/// with arrows and labels clear of what's beside their target. Global points, top-left
/// origin of the main display, as Accessibility gives them.
public struct Placement: Sendable {
    /// What a mark becomes.
    public enum Result: Sendable, Equatable {
        case draw(Placed)
        case clear
    }

    /// How close a mark may come to a password field: the room a ring, pointer or label
    /// takes around its target.
    public static let keepAway: CGFloat = 48
    /// How far around a target to look for things an arrow mustn't cover.
    static let nearby: CGFloat = 160

    /// The window the marks belong to; nil or empty when unknown.
    public let window: CGRect?
    /// Every password field's frame on screen.
    let secrets: [CGRect]
    /// What else is on screen: controls and lines of text.
    let others: [CGRect]

    public init(window: CGRect?, secrets: [CGRect] = [], others: [CGRect] = []) {
        self.window = window
        self.secrets = secrets.filter { !$0.isEmpty }
        self.others = others
    }

    /// `mark` drawn on `rect`, what its target was found at; nil when it mustn't be drawn.
    public func place(_ mark: Mark, on rect: CGRect?) -> Result? {
        if mark.kind == .clear { return .clear }
        // A spot has no edges to hug: only marks that point.
        if case .pixel = mark.target, ![.point, .circle, .arrow, .label].contains(mark.kind) { return nil }
        guard let rect, let checked = check(rect) else { return nil }
        return .draw(Placed(mark.kind, checked, text: mark.text, avoid: avoid(checked)))
    }

    /// A rect a mark may be drawn on: sized, in the window, clear of passwords.
    func check(_ found: CGRect) -> CGRect? {
        let rect = found.standardized
        guard rect.width >= 1, rect.height >= 1, rect.origin.x.isFinite, rect.origin.y.isFinite else { return nil }
        if let window, !window.isEmpty {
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
        // A tool can reach beyond the target's initial 48 pt clearance.
        let protected = secrets.map { $0.insetBy(dx: -Self.keepAway, dy: -Self.keepAway) }.filter {
            area.intersects($0)
        }
        return protected
            + others.map(\.standardized).filter { frame in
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
