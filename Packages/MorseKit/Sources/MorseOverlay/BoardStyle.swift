import AppKit
import MorseCore

/// How the board and the canvas look (docs/adr/0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md,
/// docs/design/board.md): a glass panel with a dot grid, sized to what's on it, and the
/// picture on a frame inside it with its title above, like a frame on a Figma canvas. White
/// or near-black chalk by the system's appearance, and Morse's ink for whatever the voice is
/// on now. Ruled lines, round ends, rounded boxes, like marks.
public struct BoardStyle: Sendable {
    /// The panel at its largest, without its shadow's room. It's this wide always, and only
    /// as tall as what's on it needs.
    public var size: CGSize
    public var theme: CanvasTheme
    /// Nothing on the board is drawn smaller than this, however much is on it.
    public var smallestText: CGFloat

    public var ink: CGColor { theme.accent.cg }
    public var chalk: CGColor { theme.fg.cg }
    /// Titles, edge labels, axis words.
    public var dim: CGColor { theme.muted.cg }
    public var box: CGColor { theme.surface.cg }

    public static let morse = BoardStyle(size: CGSize(width: 744, height: 520), theme: .dark, smallestText: 11)
    public static let light = BoardStyle(size: morse.size, theme: .light, smallestText: 11)

    /// The style for an appearance.
    @MainActor public static func matching(_ appearance: NSAppearance) -> BoardStyle {
        var style = morse
        style.theme = .matching(appearance)
        return style
    }

    /// The panel's corners, as macOS 26's windows.
    public static let corner: CGFloat = 26
    /// Dot grid showing round the frame, at the sides and the bottom.
    static let margin: CGFloat = 20
    /// From the panel's top to the frame's: the title sits in it.
    static let top: CGFloat = 40
    /// The title's baseline row, from the panel's top.
    static let titleY: CGFloat = 13
    /// The frame's corners, and the room inside it round the picture.
    static let frameCorner: CGFloat = 14
    static let pad: CGFloat = 20
    /// Dots on the grid, this far apart.
    static let gridStep: CGFloat = 20
    /// The empty frame shown while the first piece is coming.
    static let loadingHeight: CGFloat = 96
    /// Room round the panel in its window for the shadow.
    public static let shadowRoom: CGFloat = 32

    /// What the panel adds round the picture, top to bottom.
    static let chrome = top + 2 * pad + margin
    /// The room the picture has in the frame at most.
    public static var content: CGSize {
        CGSize(width: morse.size.width - 2 * margin - 2 * pad, height: morse.size.height - chrome)
    }
    /// The canvas's page at most, as the brain is told it (ADR 0039): the frame's room.
    public static var canvasPage: CGSize { content }

    /// The panel's height for a picture `height` tall, within its smallest and largest.
    public static func panelHeight(content height: CGFloat) -> CGFloat {
        min(morse.size.height, max(chrome + loadingHeight - 2 * pad, chrome + height).rounded())
    }

    /// The frame, inside a panel at `panel`.
    static func frame(in panel: CGRect) -> CGRect {
        CGRect(
            x: panel.minX + margin, y: panel.minY + top, width: panel.width - 2 * margin,
            height: panel.height - top - margin)
    }

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSFont {
        MorseTypeface.font(size: size, weight: weight)
    }
}

/// The board's timings, in one place, checked by `BoardTests`. Marks' rules (ADR 0028, 0031):
/// strong ease-out, under 300 ms, nothing from zero size, out the way it came, quicker.
public enum BoardMotion {
    public typealias Timing = Pill.Timing
    /// The panel fades in rising `rise` points as it opens, and leaves the same way, quicker.
    public static let panelIn = Timing(.easeOut, 0.22)
    public static let panelOut = Timing(.easeOut, MotionDuration.exit)
    public static let rise: CGFloat = 10
    /// A box, event, row or bar fades in from 96%.
    public static let piece = Timing(.easeOut, 0.2)
    /// An arrow or the timeline's axis draws on like a pen; the head follows.
    public static let stroke = MarkMotion.draw
    /// Pieces in one sentence come one after another, this far apart, at most `stagger * 2`.
    public static let stagger = 0.12
    /// The view widening to make room and the panel growing to fit, on the pill's drawer
    /// curve; bars rescaling too.
    public static let view = Timing(.drawer, 0.3)
    /// With Reduce Motion: fades, nothing draws on, grows or slides.
    public static let reducedIn = MarkMotion.reducedIn
    public static let reducedOut = MarkMotion.reducedOut
    public static let startScale: CGFloat = MarkMotion.startScale
    /// How long the board stays after Morse stops speaking: as long as marks.
    public static let linger: Duration = MarkMotion.linger
}
