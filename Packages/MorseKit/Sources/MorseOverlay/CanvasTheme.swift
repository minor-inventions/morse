import AppKit

/// The colors of the board and the canvas, one set for light mode and one for dark (ADR 0036,
/// docs/design/board.md). The panel itself is glass; what's written sits on the frame, a
/// near-solid card, so its contrast doesn't depend on the wallpaper. The canvas page gets the
/// same colors as CSS variables (`--fg`, `--muted`, `--accent`, `--line`, `--surface`, `--bg`),
/// which pages the brain writes are told to use.
public struct CanvasTheme: Sendable, Equatable {
    /// Text and strokes.
    public var fg: RGBA
    /// Labels, captions, secondary text. Solid, so it keeps its contrast.
    public var muted: RGBA
    /// The step being spoken: Morse's ink, deeper in light mode so it reads on white.
    public var accent: RGBA
    /// Rules and borders.
    public var line: RGBA
    /// Filled shapes and cells on the frame.
    public var surface: RGBA
    /// The frame the content sits on.
    public var card: RGBA
    /// The canvas's dots, on the glass.
    public var dot: RGBA
    public var dark: Bool

    public static let light = CanvasTheme(
        fg: RGBA(29, 29, 31), muted: RGBA(94, 94, 100), accent: RGBA(194, 54, 16),
        line: RGBA(60, 60, 67, 0.16), surface: RGBA(118, 118, 128, 0.08), card: RGBA(255, 255, 255, 0.97),
        dot: RGBA(0, 0, 0, 0.2), dark: false)

    public static let dark = CanvasTheme(
        fg: RGBA(245, 245, 247), muted: RGBA(161, 161, 168), accent: RGBA(255, 112, 70),
        line: RGBA(255, 255, 255, 0.14), surface: RGBA(255, 255, 255, 0.07), card: RGBA(38, 38, 42, 0.97),
        dot: RGBA(255, 255, 255, 0.2), dark: true)

    /// The theme for an appearance: dark for any dark appearance, else light.
    @MainActor public static func matching(_ appearance: NSAppearance) -> CanvasTheme {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
    }

    /// The CSS variables, for the page's `:root`.
    public var css: String {
        "--fg: \(fg.css); --muted: \(muted.css); --accent: \(accent.css); --line: \(line.css); "
            + "--surface: \(surface.css); --bg: transparent; --card: \(card.css); --dot: \(dot.css);"
    }
}

/// A color in sRGB, 0–255, with alpha 0–1.
public struct RGBA: Sendable, Equatable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public var cg: CGColor { CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }
    public var css: String {
        a >= 1 ? "rgb(\(Int(r)) \(Int(g)) \(Int(b)))" : "rgb(\(Int(r)) \(Int(g)) \(Int(b)) / \(a))"
    }

    /// This color laid over `under`, as one opaque color.
    public func over(_ under: RGBA) -> RGBA {
        RGBA(r * a + under.r * (1 - a), g * a + under.g * (1 - a), b * a + under.b * (1 - a))
    }

    /// WCAG relative luminance.
    public var luminance: Double {
        func channel(_ v: Double) -> Double {
            let c = v / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    /// WCAG contrast ratio between two opaque colors.
    public func contrast(_ other: RGBA) -> Double {
        let (x, y) = (luminance, other.luminance)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}
