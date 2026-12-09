import AppKit
import Testing

@testable import MorseOverlay

/// The board's and the canvas's look (docs/design/board.md): text keeps its contrast whatever
/// the glass shows, the panel fits what's on it, and pages get the theme as CSS variables.
@MainActor
@Suite struct CanvasLookTests {
    @Test("Text, labels and ink on the frame pass 4.5:1 over a white and a black desktop", arguments: [true, false])
    func contrast(dark: Bool) {
        let theme: CanvasTheme = dark ? .dark : .light
        for desktop in [RGBA(255, 255, 255), RGBA(0, 0, 0)] {
            let frame = theme.card.over(desktop)
            for (name, color) in [("fg", theme.fg), ("muted", theme.muted), ("accent", theme.accent)] {
                #expect(color.contrast(frame) >= 4.5, "\(dark ? "dark" : "light") \(name) over \(desktop)")
            }
        }
    }

    @Test("The six hues pass 4.5:1 on the frame over a white and a black desktop", arguments: [true, false])
    func hues(dark: Bool) {
        let theme: CanvasTheme = dark ? .dark : .light
        #expect(theme.hues.count == CanvasTheme.hueNames.count)
        for desktop in [RGBA(255, 255, 255), RGBA(0, 0, 0)] {
            let frame = theme.card.over(desktop)
            for (name, color) in zip(CanvasTheme.hueNames, theme.hues) {
                #expect(color.a == 1, "\(name) must be solid")
                #expect(color.contrast(frame) >= 4.5, "\(dark ? "dark" : "light") \(name) over \(desktop)")
            }
        }
    }

    @Test("The hues are told apart: 20° of hue or more from each other and the ink", arguments: [true, false])
    func huesApart(dark: Bool) {
        let theme: CanvasTheme = dark ? .dark : .light
        let all = Array(zip(CanvasTheme.hueNames, theme.hues)) + [("accent", theme.accent)]
        for (i, a) in all.enumerated() {
            for b in all[(i + 1)...] {
                let d = abs(a.1.hue - b.1.hue)
                #expect(min(d, 360 - d) >= 20, "\(a.0) and \(b.0) are too close in \(dark ? "dark" : "light")")
            }
        }
    }

    @Test("Light mode's ink is deeper than dark mode's, and both are Morse's orange")
    func ink() {
        #expect(CanvasTheme.light.accent.luminance < CanvasTheme.dark.accent.luminance)
        for ink in [CanvasTheme.light.accent, CanvasTheme.dark.accent] { #expect(ink.r > ink.g && ink.g > ink.b) }
    }

    @Test("The panel is as tall as its content and frame, between its smallest and largest")
    func height() {
        let smallest = BoardStyle.panelHeight(content: 0)
        #expect(smallest > BoardStyle.chrome && smallest < 200)
        #expect(BoardStyle.panelHeight(content: 200) == BoardStyle.chrome + 200)
        #expect(BoardStyle.panelHeight(content: 2000) == BoardStyle.morse.size.height)
        #expect(BoardStyle.content.height == BoardStyle.morse.size.height - BoardStyle.chrome)
        var last: CGFloat = 0
        for h in stride(from: 0, through: 600, by: 20) {
            let panel = BoardStyle.panelHeight(content: CGFloat(h))
            #expect(panel >= last)
            last = panel
        }
    }

    @Test("A board's panel grows with it, never past its largest, and starts small")
    func boardGrows() {
        var layout = BoardLayout(kind: .compare, title: "T")
        layout.add([.columns(["A", "B"])])
        var heights: [CGFloat] = []
        for row in 0..<6 {
            layout.add([.row(label: "Row \(row)", cells: ["a", "b"])])
            let painter = BoardPainter(layout: layout, starts: Array(repeating: 0, count: layout.steps))
            heights.append(painter.panelHeight(at: 10))
        }
        #expect(heights.first! < BoardStyle.morse.size.height * 0.6)
        #expect(zip(heights, heights.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(heights.allSatisfy { $0 <= BoardStyle.morse.size.height })
    }

    @Test("Pages get the theme as CSS variables in both appearances, and draw no background of their own")
    func variables() {
        let html = PageShell.html()
        for name in ["--fg", "--muted", "--accent", "--line", "--surface"] {
            #expect(html.contains("\(name): \(CanvasTheme.light.value(name))"))
            #expect(html.contains("\(name): \(CanvasTheme.dark.value(name))"))
        }
        for (index, name) in CanvasTheme.hueNames.enumerated() {
            #expect(html.contains("--\(name): \(CanvasTheme.light.hues[index].css)"))
            #expect(html.contains("--\(name): \(CanvasTheme.dark.hues[index].css)"))
        }
        #expect(html.contains("--bg: transparent"))
        #expect(html.contains("color-scheme: light dark") && html.contains("prefers-color-scheme: dark"))
        #expect(html.contains("background: transparent"))
    }

    @Test("The theme follows the appearance")
    func appearance() {
        #expect(CanvasTheme.matching(NSAppearance(named: .darkAqua)!) == .dark)
        #expect(CanvasTheme.matching(NSAppearance(named: .aqua)!) == .light)
        #expect(BoardStyle.matching(NSAppearance(named: .aqua)!).theme == .light)
    }
}

extension CanvasTheme {
    fileprivate func value(_ name: String) -> String {
        switch name {
        case "--fg": fg.css
        case "--muted": muted.css
        case "--accent": accent.css
        case "--line": line.css
        default: surface.css
        }
    }
}
