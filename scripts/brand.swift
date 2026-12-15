// Draws the Morse companion and writes the assets that use it
//   App/Assets.xcassets/mark-<state>.imageset   menu bar template images (vector PDF)
//   App/AppIcon.icon                             the app icon, for Icon Composer and Xcode
//   docs/brand/                                  mark SVGs and the wordmark, for the README and anyone else
//   scripts/dmg/                                 the installer window's background, @1x and @2x
// Run with `just brand` after changing the geometry below, and commit what it writes.

import AppKit
import CoreText

// MARK: - Menu bar companion, in a 22 × 16 pt box, y down

let size = (width: 22.0, height: 16.0)

// Each piece is a circle or a capsule. The eyes are holes in the same
// path as the head, so even the highlighted menu bar shows through them.
let face = [
    CGRect(x: 7.5, y: 2.5, width: 14.5, height: 11),
    CGRect(x: 12, y: 6, width: 2, height: 4),
    CGRect(x: 17, y: 6, width: 2, height: 4),
]
let states: [(name: String, parts: [CGRect])] = [
    ("idle", [CGRect(x: 0.5, y: 5.5, width: 5, height: 5)] + face),
    (
        "listening",
        [
            CGRect(x: 0, y: 5.5, width: 1.5, height: 5),
            CGRect(x: 2.5, y: 3, width: 1.5, height: 10),
            CGRect(x: 5, y: 5.5, width: 1.5, height: 5),
        ] + face
    ),
    (
        "working",
        [
            CGRect(x: 0.5, y: 1, width: 4, height: 4),
            CGRect(x: 1.5, y: 6.5, width: 3, height: 3),
            CGRect(x: 4, y: 11, width: 2, height: 2),
        ] + face
    ),
    (
        "problem",
        [
            CGRect(x: 2, y: 1.5, width: 2.5, height: 8),
            CGRect(x: 1.75, y: 11.5, width: 3, height: 3),
        ] + face
    ),
]

func draw(_ parts: [CGRect], in context: CGContext, color: CGColor) {
    let path = CGMutablePath()
    for box in parts {
        let radius = min(box.width, box.height) / 2
        path.addRoundedRect(in: box, cornerWidth: radius, cornerHeight: radius)
    }
    context.setFillColor(color)
    context.addPath(path)
    context.fillPath(using: .evenOdd)
}

func svg(_ parts: [CGRect], fill: String) -> String {
    let paths = parts.map { box in
        let r = min(box.width, box.height) / 2
        let arc = "A\(r) \(r) 0 0 1"
        if box.width > box.height {
            return """
                M\(box.minX + r) \(box.minY) H\(box.maxX - r) \(arc) \(box.maxX - r) \(box.maxY) \
                H\(box.minX + r) \(arc) \(box.minX + r) \(box.minY)Z
                """
        }
        return """
            M\(box.minX) \(box.minY + r) \(arc) \(box.maxX) \(box.minY + r) \
            V\(box.maxY - r) \(arc) \(box.minX) \(box.maxY - r)Z
            """
    }
    return """
        <svg xmlns="http://www.w3.org/2000/svg" width="\(size.width)" height="\(size.height)" viewBox="0 0 \(size.width) \(size.height)">
          <path fill="\(fill)" fill-rule="evenodd" d="\(paths.joined(separator: "\n"))"/>
        </svg>

        """
}

func pdf(_ parts: [CGRect]) -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: size.width, height: size.height)
    let consumer = CGDataConsumer(data: data as CFMutableData)!
    let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
    context.beginPDFPage(nil)
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    draw(parts, in: context, color: CGColor(gray: 0, alpha: 1))
    context.endPDFPage()
    context.closePDF()
    return data as Data
}

func png(width: Int, height: Int, _ paint: (CGContext) -> Void) -> Data {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    paint(context)
    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

// MARK: - Colours (App/Look.swift)

func srgb(_ hex: Int) -> CGColor {
    CGColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
func iconColor(_ hex: Int) -> String {
    String(
        format: "srgb:%.5f,%.5f,%.5f,1.00000", Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255,
        Double(hex & 0xFF) / 255)
}
let paper = 0xFBF9F4
let ink = 0x23211D
let darkPaper = 0x1C1B19
let darkInk = 0xECE8DF
let accent = 0x2D4A8A

// MARK: - Write

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let fm = FileManager.default
func write(_ data: Data, _ path: String) throws {
    let url = root.appendingPathComponent(path)
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url)
}
func write(_ text: String, _ path: String) throws { try write(Data(text.utf8), path) }

// Menu bar: one vector PDF per state, drawn as a template so macOS tints it for light,
// dark and highlighted menu bars. A vector image serves @1x and @2x alike.
try write(
    """
    {
      "info" : { "author" : "xcode", "version" : 1 }
    }

    """, "App/Assets.xcassets/Contents.json")
for state in states {
    let folder = "App/Assets.xcassets/mark-\(state.name).imageset"
    try write(pdf(state.parts), "\(folder)/mark-\(state.name).pdf")
    try write(
        """
        {
          "images" : [
            {
              "filename" : "mark-\(state.name).pdf",
              "idiom" : "universal"
            }
          ],
          "info" : { "author" : "xcode", "version" : 1 },
          "properties" : {
            "preserves-vector-representation" : true,
            "template-rendering-intent" : "template"
          }
        }

        """, "\(folder)/Contents.json")
    try write(svg(state.parts, fill: "#23211D"), "docs/brand/mark-\(state.name).svg")
}

// App icon: the Control companion at rest. The 38-unit mark has two
// extra units on the right to balance the head and separate the eyes at 16 px.
// Cut the eyes out so they take on the system background in every appearance.
try write(
    """
    <svg xmlns="http://www.w3.org/2000/svg" width="760" height="494" viewBox="0 -3 40 26">
      <g fill="#23211D">
        <circle cx="4" cy="10" r="4"/>
        <path fill-rule="evenodd"
          d="M21 0H28a10 10 0 0 1 0 20H21a10 10 0 0 1 0-20Z
             M20.7 8.4v3.2a1.3 1.3 0 0 0 2.6 0V8.4a1.3 1.3 0 0 0 -2.6 0Z
             M28.2 8.4v3.2a1.3 1.3 0 0 0 2.6 0V8.4a1.3 1.3 0 0 0 -2.6 0Z"/>
      </g>
    </svg>

    """, "App/AppIcon.icon/Assets/mark.svg")
try write(
    """
    {
      "fill" : {
        "linear-gradient" : [
          "\(iconColor(0xFFFEFC))",
          "\(iconColor(0xEEE9DE))"
        ]
      },
      "groups" : [
        {
          "layers" : [
            {
              "fill-specializations" : [
                { "appearance" : "dark", "value" : { "solid" : "\(iconColor(paper))" } },
                { "appearance" : "tinted", "value" : { "solid" : "\(iconColor(0xFFFFFF))" } }
              ],
              "image-name" : "mark.svg",
              "name" : "mark"
            }
          ],
          "shadow" : {
            "kind" : "neutral",
            "opacity" : 0.5
          },
          "translucency" : {
            "enabled" : true,
            "value" : 0.3
          }
        }
      ],
      "supported-platforms" : {
        "squares" : [
          "macOS"
        ]
      }
    }

    """, "App/AppIcon.icon/icon.json")

// Wordmark: the mark and "Morse" in New York, as the window's headings. PNG, since
// New York can't travel inside an SVG.
for (name, background, foreground) in [("light", paper, ink), ("dark", darkPaper, darkInk)] {
    let scale = 2.0
    let fontSize = 64.0
    let system = NSFont.systemFont(ofSize: fontSize * scale)
    let serif: CTFont =
        system.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: fontSize * scale) } ?? system
    let text = NSAttributedString(
        string: "Morse",
        attributes: [
            .font: serif, .foregroundColor: NSColor(cgColor: srgb(foreground))!, .kern: -0.96 * scale,
        ])
    let line = CTLineCreateWithAttributedString(text)
    let textWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
    let markHeight = fontSize * 0.52 * scale
    let markWidth = markHeight * size.width / size.height
    let gap = 18 * scale
    let pad = 40 * scale
    let width = Int(pad * 2 + markWidth + gap + textWidth)
    let height = Int(fontSize * scale * 1.9)
    try write(
        png(width: width, height: height) { context in
            context.setFillColor(srgb(background))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // The mark sits level with the middle of the capitals.
            let capHeight = CTFontGetCapHeight(serif)
            let baseline = Double(height) / 2 + CTFontGetCapHeight(serif) / 2
            context.saveGState()
            context.translateBy(x: pad, y: baseline - capHeight / 2 - markHeight / 2)
            context.scaleBy(x: markHeight / size.height, y: markHeight / size.height)
            draw(states[0].parts, in: context, color: srgb(foreground))
            context.restoreGState()
            context.saveGState()
            context.translateBy(x: pad + markWidth + gap, y: baseline)
            context.scaleBy(x: 1, y: -1)
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
        }, "docs/brand/wordmark-\(name).png")
}
// Installer window (scripts/release.sh lays it out): the mark at the top, Morse on the left,
// Applications on the right, and the dash as an arrow between them. Finder picks the
// colour of the names under the icons itself (black here, even in Dark mode), so the
// background is a mid blue that black or white can be read on (about 4.4:1 each).
let dmg = (width: 560.0, height: 360.0, iconY: 200.0, appX: 150.0, applicationsX: 410.0)
let dmgBlue = 0x5A72A8
for scale in [1.0, 2.0] {
    let width = Int(dmg.width * scale)
    let height = Int(dmg.height * scale)
    let file = scale == 1 ? "background.png" : "background@2x.png"
    try write(
        png(width: width, height: height) { context in
            context.scaleBy(x: scale, y: scale)
            context.setFillColor(srgb(dmgBlue))
            context.fill(CGRect(x: 0, y: 0, width: dmg.width, height: dmg.height))
            // The mark, 26 pt tall, centred near the top.
            let markScale = 26 / size.height
            context.saveGState()
            context.translateBy(x: dmg.width / 2 - size.width * markScale / 2, y: 56)
            context.scaleBy(x: markScale, y: markScale)
            draw(states[0].parts, in: context, color: srgb(paper))
            context.restoreGState()
            // The arrow: a dash with a head, at the icons' height, in paper, quieter than the mark.
            let arrow = srgb(paper).copy(alpha: 0.7)!
            let y = dmg.iconY
            let from = dmg.appX + 76
            let to = dmg.applicationsX - 76
            context.setStrokeColor(arrow)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(4)
            // One path, so where the head meets the shaft isn't drawn twice.
            context.addLines(between: [CGPoint(x: from, y: y), CGPoint(x: to, y: y)])
            context.addLines(between: [
                CGPoint(x: to - 10, y: y - 10), CGPoint(x: to, y: y), CGPoint(x: to - 10, y: y + 10),
            ])
            context.strokePath()
        }, "scripts/dmg/\(file)")
}
print("Wrote the menu bar marks, the app icon, docs/brand and the installer background.")
