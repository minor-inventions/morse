import AppKit
import CoreText
import Testing

@testable import MorseOverlay

struct MorseTypefaceTests {
    private let app = morseRepository.appending(path: "App")

    @Test("Morse bundles the four Allo weights, the shortcut symbols and the font license")
    func fonts() throws {
        let info = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: app.appending(path: "Info.plist")), options: [], format: nil)
        let path = try #require((info as? [String: Any])?["ATSApplicationFontsPath"] as? String)
        let folder = app.appending(path: path)
        let license = try String(contentsOf: folder.appending(path: "OFL.txt"), encoding: .utf8)
        #expect(license.contains("Josh Puckett"))
        #expect(license.contains("SIL OPEN FONT LICENSE"))
        for weight: NSFont.Weight in [.regular, .medium, .semibold, .bold] {
            let name = MorseTypeface.name(for: weight)
            let font = try face(in: folder, name: name)
            #expect(font.fontName == name)
            for scalar in "⌘⌥⌃⇧,Q…".unicodeScalars {
                #expect(font.coveredCharacterSet.contains(scalar))
            }
        }
    }

    @Test("All four weights use the chosen Allo alternates, without a slashed zero or a foot on the one")
    func alternates() throws {
        for weight: NSFont.Weight in [.regular, .medium, .semibold, .bold] {
            let face = try face(in: app.appending(path: "Fonts"), name: MorseTypeface.name(for: weight))
            let font = MorseTypeface.styled(face)
            #expect(font.fontName == face.fontName)
            #expect(font.pointSize == face.pointSize)
            #expect(
                glyphs("alI01469$¢.i", font) == [
                    "a.1", "l.ss02", "I.1", "zero", "one", "four.ss01", "six.ss01", "nine.ss01",
                    "dollar.ss04", "cent.ss04", "period.ss05", "i.ss05",
                ])
            #expect(
                glyphs("-> <- => <-> <=>", font) == [
                    "rightArrow", "space", "leftArrow", "space", "rightDoubleArrow", "space",
                    "leftRightArrow", "space", "leftRightDoubleArrow",
                ])
            #expect(glyphs("a->b", font) == ["a.1", "hyphen", "greater", "b"])
        }
    }

    @Test("Panel headings, rows and labels use Allo's intermediate weights and retain the alternates")
    func roundedLabels() throws {
        let url = app.appending(path: "Fonts/AlloVariable.ttf")
        let data = try #require(CGDataProvider(url: url as CFURL))
        let outlines = try #require(CGFont(data))
        let face = CTFontCreateWithGraphicsFont(outlines, 14, nil, nil) as NSFont
        #expect(face.fontName == MorseTypeface.variableName)
        for weight: CGFloat in [450, 480, 500, 520, 530, 550, 700] {
            let font = MorseTypeface.styled(face, roundedWeight: weight)
            let axes = try #require(CTFontCopyVariation(font) as? [NSNumber: NSNumber])
            #expect(axes[0x77676874]?.doubleValue == Double(weight))  // wght
            #expect(axes[0x524f4e44]?.doubleValue == 75)  // ROND
            #expect(font.pointSize == 14)
            #expect(glyphs("alI4 ->", font) == ["a.1", "l.ss02", "I.1", "four.ss01", "space", "rightArrow"])
        }
        let count = MorseTypeface.styled(face, figures: .tabular, roundedWeight: 500)
        #expect(glyphs("469", count) == ["four.tf.ss01", "six.tf.ss01", "nine.tf.ss01"])
        #expect(widths(count).count == 1)
    }

    @Test("Counters use equal advances and keep the open figures. Prose digits remain proportional")
    func figures() throws {
        let face = try face(in: app.appending(path: "Fonts"), name: "Allo-Regular")
        let table = MorseTypeface.styled(face, figures: .tabular)
        #expect(glyphs("469", table) == ["four.tf.ss01", "six.tf.ss01", "nine.tf.ss01"])
        #expect(widths(table).count == 1)
        #expect(widths(MorseTypeface.styled(face)).count > 1)
    }

    private func widths(_ font: NSFont) -> Set<Double> {
        Set(
            "0123456789".map { digit in
                let value = NSAttributedString(string: String(digit), attributes: [.font: font])
                return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(value), nil, nil, nil)
            })
    }

    @Test("A font is made once for its face, size, weight and figures, and a different one is never reused")
    func fontsAreMadeOnce() {
        let cache = FontCache()
        let keys = [
            FontCache.Key(name: "A", size: 13, figures: .proportional),
            .init(name: "B", size: 13, figures: .proportional), .init(name: "A", size: 14, figures: .proportional),
            .init(name: "A", size: 13, figures: .tabular), .init(name: "A", size: 13, figures: .fraction),
            .init(name: "A", size: 13, roundedWeight: 480, figures: .proportional),
            .init(name: "A", size: 13, roundedWeight: 700, figures: .proportional),
        ]
        var made = 0
        for _ in 0..<3 {
            for (i, key) in keys.enumerated() {
                let font = cache.font(key) {
                    made += 1
                    return .systemFont(ofSize: CGFloat(20 + i))
                }
                #expect(font?.pointSize == CGFloat(20 + i))
            }
        }
        #expect(made == keys.count)
    }

    @Test("Kept fonts stay within the limit, and a missing face is looked for again")
    func keptFontsAreBounded() {
        let cache = FontCache(limit: 8)
        #expect(cache.font(.init(name: "A", size: 1, figures: .proportional)) { nil } == nil)
        #expect(cache.count == 0)
        DispatchQueue.concurrentPerform(iterations: 2000) { i in
            let size = CGFloat(10 + i % 40)
            let font = cache.font(.init(name: "A", size: size, figures: .proportional)) { .systemFont(ofSize: size) }
            #expect(font?.pointSize == size)
            #expect(cache.count <= 8)
        }
    }

    @Test("Only fractions in prose get numerator and denominator forms")
    func fractions() throws {
        let face = try face(in: app.appending(path: "Fonts"), name: "Allo-Regular")
        #expect(glyphs("1/2", MorseTypeface.styled(face)) == ["one", "slash", "two"])
        #expect(glyphs("1/2", MorseTypeface.styled(face, figures: .fraction)) == ["one.numr", "fraction", "two.dnom"])
        let text = "🥣 Add 1/2 cup, then 2 3/4 tsp on 3/4. Save 1/8 of it. See 12/15/2026."
        let parts = MorseTypeface.fractionRanges(in: text).map { String(text[$0]) }
        #expect(parts == ["1/2", "3/4", "1/8"])
        #expect(MorseTypeface.fractionRanges(in: "3/4").count == 1)
        #expect(MorseTypeface.fractionRanges(in: "Use a 5/16-inch wrench.").count == 1)
        #expect(MorseTypeface.fractionRanges(in: "1/2 + 1/4 = 3/4").count == 3)
        for literal in [
            "12/15", "12/15/2026 2026/12/15 12/15 01/02 by 3/4", "Feb 2026\n3/4",
            "src/1/2/file 1/2.txt https://example.org/3/4",
            "v1/2 1/2beta #3/4 1/2/3", "Step 1/2, page 3/4, 2/2 complete", "0/1 1/0 3/2",
        ] {
            #expect(MorseTypeface.fractionRanges(in: literal).isEmpty)
        }
    }

    private func glyphs(_ text: String, _ font: NSFont) -> [String] {
        let value = NSAttributedString(string: text, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(value)
        var result: [String] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            var ids = [CGGlyph](repeating: 0, count: CTRunGetGlyphCount(run))
            CTRunGetGlyphs(run, CFRange(), &ids)
            result += ids.map { CTFontCopyNameForGlyph(font, $0) as String? ?? "?" }
        }
        #expect(value.string == text)
        return result
    }

    // Open the bundled outlines directly. The test process never installs or registers a font.
    private func face(in folder: URL, name: String) throws -> NSFont {
        let file = folder.appending(path: name + ".otf")
        let data = try #require(CGDataProvider(url: file as CFURL))
        let font = try #require(CGFont(data))
        return CTFontCreateWithGraphicsFont(font, 15, nil, nil) as NSFont
    }
}
