import CoreGraphics

/// What the brain pointed at, the way it named it in a mark
/// (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md): `"Export button"`, maybe with
/// the element number it saw the thing under, or, from v2's marks, a spot in the picture.
/// The `Locator` turns it into a rect on screen, or nothing.
public struct Reference: Sendable, Equatable {
    /// The thing as it shows on screen: its words or label, maybe with what kind of thing
    /// it is. Empty for a bare number or a spot.
    public var description: String
    /// An element's number from the screen description, when the brain gave one.
    public var element: Int?
    /// A spot in the picture Morse sent, in its pixels, top-left origin (v2's `@x,y`).
    public var pixel: CGPoint?

    public init(_ description: String = "", element: Int? = nil, pixel: CGPoint? = nil) {
        self.description = description
        self.element = element
        self.pixel = pixel
    }
}

/// A rect the locator found, and how sure it is.
public struct Located: Sendable, Equatable {
    /// Global points, top-left origin of the main display, as Accessibility gives them.
    public var rect: CGRect
    /// 0 to 1. The `Locator` draws only at or above its threshold.
    public var confidence: Double
    /// Which resolver found it: "elements", "text", "spot".
    public var resolver: String
    /// What it matched: an element's label or a line's words. For the debug snapshot only;
    /// it's screen content, so never logged.
    public var matched: String

    public init(_ rect: CGRect, confidence: Double, resolver: String, matched: String = "") {
        self.rect = rect
        self.confidence = confidence
        self.resolver = resolver
        self.matched = matched
    }
}
