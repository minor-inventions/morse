import AppKit

/// The colors of the board and the canvas, one set for light mode and one for dark (ADR 0036,
/// docs/design/board.md). Text, muted text and the card are Morse's paper and ink, the same
/// values as `Look` in the app (ADR 0061, 0062): change them together. The panel itself is glass; what's written sits on the frame, a
/// near-solid card, so its contrast doesn't depend on the wallpaper. The canvas page gets the
/// same colors as CSS variables (`--fg`, `--muted`, `--accent`, `--line`, `--surface`, `--bg`,
/// and the six hues `--red` … `--purple`), which pages the brain writes are told to use.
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
    /// Six hues for meaning on canvas pages (ADR 0042), in `hueNames` order: one per system or
    /// kind of thing, the same everywhere on a page. Solid and 4.5:1 on the frame, so they can
    /// carry text; pages tint fills with them through `color-mix`.
    public var hues: [RGBA]
    public var dark: Bool

    /// The hues' CSS names, without the `--`.
    public static let hueNames = ["red", "amber", "green", "teal", "blue", "purple"]

    public static let light = CanvasTheme(
        fg: RGBA(33, 32, 30), muted: RGBA(108, 105, 100), accent: RGBA(194, 54, 16),
        line: RGBA(33, 32, 30, 0.16), surface: RGBA(33, 32, 30, 0.06), card: RGBA(251, 250, 248, 0.97),
        dot: RGBA(0, 0, 0, 0.2),
        hues: [
            RGBA(190, 18, 60), RGBA(151, 90, 0), RGBA(26, 127, 55), RGBA(11, 122, 117), RGBA(29, 95, 214),
            RGBA(126, 58, 242),
        ], dark: false)

    public static let dark = CanvasTheme(
        fg: RGBA(242, 241, 238), muted: RGBA(166, 163, 157), accent: RGBA(255, 112, 70),
        line: RGBA(242, 241, 238, 0.14), surface: RGBA(242, 241, 238, 0.07), card: RGBA(31, 30, 28, 0.97),
        dot: RGBA(255, 255, 255, 0.2),
        hues: [
            RGBA(251, 113, 133), RGBA(251, 191, 36), RGBA(74, 222, 128), RGBA(45, 212, 191), RGBA(96, 165, 250),
            RGBA(196, 181, 253),
        ], dark: true)

    /// The theme for an appearance: dark for any dark appearance, else light.
    @MainActor public static func matching(_ appearance: NSAppearance) -> CanvasTheme {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
    }

    /// The CSS variables, for the page's `:root`.
    public var css: String {
        "--fg: \(fg.css); --muted: \(muted.css); --accent: \(accent.css); --line: \(line.css); "
            + "--surface: \(surface.css); --bg: transparent; --card: \(card.css); --dot: \(dot.css);"
            + zip(Self.hueNames, hues).map { " --\($0): \($1.css);" }.joined()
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

    /// The hue angle in degrees, 0–360 (HSL).
    public var hue: Double {
        let (r, g, b) = (r / 255, g / 255, b / 255)
        let hi = max(r, g, b), lo = min(r, g, b), d = hi - lo
        guard d > 0 else { return 0 }
        let sector: Double
        switch hi {
        case r: sector = (g - b) / d + (g < b ? 6 : 0)
        case g: sector = (b - r) / d + 2
        default: sector = (r - g) / d + 4
        }
        return sector * 60
    }

    /// WCAG contrast ratio between two opaque colors.
    public func contrast(_ other: RGBA) -> Double {
        let (x, y) = (luminance, other.luminance)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}
