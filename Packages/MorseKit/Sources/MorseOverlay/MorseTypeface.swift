import AppKit
import CoreText

/// AppKit and SwiftUI use the same faces. The app registers its bundled fonts
/// through ATSApplicationFontsPath. Standalone tools can fall back to macOS.
public enum MorseTypeface {
    static let variableName = "AlloVariable-Regular"
    private static let made = FontCache()

    public static func name(for weight: NSFont.Weight) -> String {
        if weight >= .bold { return "Allo-Bold" }
        if weight >= .semibold { return "Allo-SemiBold" }
        if weight >= .medium { return "Allo-Medium" }
        return "Allo-Regular"
    }

    public enum Figures: Sendable {
        case proportional, tabular, fraction
    }

    public static func font(
        size: CGFloat, weight: NSFont.Weight = .regular, figures: Figures = .proportional
    ) -> NSFont {
        let name = name(for: weight)
        let font = made.font(.init(name: name, size: size, figures: figures)) {
            NSFont(name: name, size: size).map { styled($0, figures: figures) }
        }
        return font ?? .systemFont(ofSize: size, weight: weight)
    }

    /// Navigation and headlines use the variable face. Leave running text on
    /// the original static outlines so that line breaks and counters stay put.
    public static func font(size: CGFloat, roundedWeight: CGFloat, figures: Figures = .proportional) -> NSFont {
        let key = FontCache.Key(name: variableName, size: size, roundedWeight: roundedWeight, figures: figures)
        let rounded = made.font(key) {
            NSFont(name: variableName, size: size).map {
                styled($0, figures: figures, roundedWeight: roundedWeight)
            }
        }
        return rounded ?? font(size: size, weight: roundedWeight >= 700 ? .bold : .medium, figures: figures)
    }

    /// Allo's single-story a, tailed l, serif I, open 4/6/9, broken-bar currency,
    /// round dots and contextual arrows. The individual l and I variants leave 0 and 1 alone.
    static func styled(_ font: NSFont, figures: Figures = .proportional, roundedWeight: CGFloat? = nil) -> NSFont {
        var tags = ["ss01", "cv03", "cv04", "ss03", "ss04", "ss05", "clig"]
        switch figures {
        case .proportional: break
        case .tabular: tags.append("tnum")
        case .fraction: tags.append("frac")
        }
        let features = tags.map { tag in
            [kCTFontOpenTypeFeatureTag: tag, kCTFontOpenTypeFeatureValue: 1] as [CFString: Any]
        }
        var attributes: [CFString: Any] = [kCTFontFeatureSettingsAttribute: features]
        if let roundedWeight {
            // OpenType axis identifiers, in the same units as the font's own axes.
            attributes[kCTFontVariationAttribute] =
                [
                    0x77676874: roundedWeight,  // wght
                    0x524F4E44: 75,  // ROND
                    0x6F70737A: 14,  // opsz
                ] as [Int: CGFloat]
        }
        let settings = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        return CTFontCreateCopyWithAttributes(font, 0, nil, settings) as NSFont
    }

    // A slash can also belong to a date, path or progress label. Look for
    // whole numbers, arithmetic signs and units on the same line as the fraction.
    private static let fraction = try! NSRegularExpression(
        pattern: #"(?<![^\s(])([1-9][0-9]?)/([1-9][0-9]?)(?=$|[\s),;!?-]|\.(?:\s|$))"#)
    private static let wholeOrOperator = try! NSRegularExpression(pattern: #"(?<!\S)(?:[0-9]+|[+−×÷=])\h+\z"#)
    private static let quantity = try! NSRegularExpression(
        pattern: #"^\h+[+−×÷=]\h+|^(?:\h+|-)(?:of|cups?|tsp|tbsp|teaspoons?|tablespoons?|oz|lbs?|g|kg|ml|l|"#
            + #"mm|cm|m|km|inch(?:es)?|feet|ft|yards?|miles?|seconds?|minutes?|hours?|days?)\b"#,
        options: .caseInsensitive)

    public static func fractionRanges(in text: String) -> [Range<String.Index>] {
        guard text.contains("/") else { return [] }
        let all = NSRange(text.startIndex..., in: text)
        return fraction.matches(in: text, range: all).compactMap { match in
            guard let range = Range(match.range, in: text),
                let top = Range(match.range(at: 1), in: text), let bottom = Range(match.range(at: 2), in: text),
                let numerator = Int(text[top]), let denominator = Int(text[bottom]), numerator < denominator
            else { return nil }
            // Without context, stick to familiar parts and measuring increments.
            if match.range == all {
                return [2, 3, 4, 5, 6, 8, 10, 12, 16, 32, 64].contains(denominator) ? range : nil
            }
            let before = NSRange(text[..<range.lowerBound].suffix(16).startIndex..<range.lowerBound, in: text)
            let after = NSRange(range.upperBound..<text[range.upperBound...].prefix(24).endIndex, in: text)
            if wholeOrOperator.firstMatch(in: text, range: before) != nil
                || quantity.firstMatch(in: text, range: after) != nil
            {
                return range
            }
            return nil
        }
    }
}
