import AppKit
import MorseCore

/// How the board looks (docs/adr/0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md,
/// docs/design/board.md): the pill's near-black panel, white chalk, and the marks' one warm
/// ink for whatever the voice is on now. Ruled lines, round ends, rounded boxes, like marks.
public struct BoardStyle: Sendable {
    /// The panel, without its shadow's room.
    public var size: CGSize
    public var fill: CGColor
    public var ink: CGColor
    public var chalk: CGColor
    /// Titles, edge labels, axis words.
    public var dim: CGColor
    public var box: CGColor
    /// Nothing on the board is drawn smaller than this, however much is on it.
    public var smallestText: CGFloat

    public static let morse = BoardStyle(
        size: CGSize(width: 720, height: 420),
        fill: CGColor(gray: 0.12, alpha: 1),
        ink: MarkStyle.morse.ink,
        chalk: CGColor(gray: 1, alpha: 0.82),
        dim: CGColor(gray: 1, alpha: 0.58),
        box: CGColor(gray: 0.17, alpha: 1),
        smallestText: 11)

    /// The room the canvas's page has under its title (ADR 0039), as the brain is told it:
    /// the panel less its padding and the title line.
    public static var canvasPage: CGSize {
        CGSize(width: morse.size.width - 2 * pad, height: morse.size.height - 2 * pad - pageTitleRoom)
    }
    /// The canvas's title line and the space under it.
    static let pageTitleRoom: CGFloat = 32

    /// Room round the picture inside the panel, and above it for the title.
    static let pad: CGFloat = 28
    static let titleRoom: CGFloat = 26
    /// Room round the panel in its window for the shadow.
    public static let shadowRoom: CGFloat = 32
    static let corner: CGFloat = 20

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }
}

/// The board's timings, in one place, checked by `BoardTests`. Marks' rules (ADR 0028, 0031):
/// strong ease-out, under 300 ms, nothing from zero size, out the way it came, quicker.
public enum BoardMotion {
    public typealias Timing = Pill.Timing
    /// The panel fades in from 96% with its first piece, and leaves the same way.
    public static let panelIn = Timing(.easeOut, 0.2)
    public static let panelOut = Timing(.easeOut, 0.16)
    /// A box, event, row or bar fades in from 96%.
    public static let piece = Timing(.easeOut, 0.2)
    /// An arrow or the timeline's axis draws on like a pen; the head follows.
    public static let stroke = MarkMotion.draw
    /// Pieces in one sentence come one after another, this far apart, at most `stagger * 2`.
    public static let stagger = 0.12
    /// The view widening to make room, on the pill's drawer curve; bars rescaling too.
    public static let view = Timing(.drawer, 0.3)
    /// With Reduce Motion: fades, nothing draws on, grows or slides.
    public static let reducedIn = MarkMotion.reducedIn
    public static let reducedOut = MarkMotion.reducedOut
    public static let startScale: CGFloat = MarkMotion.startScale
    /// How long the board stays after Morse stops speaking: as long as marks.
    public static let linger: Duration = MarkMotion.linger
}
