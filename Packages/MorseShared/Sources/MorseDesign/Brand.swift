import CoreText
import SwiftUI

/// Keep the Mac's dynamic AppKit colors and the phone's warmer canvas.
public enum MorsePalette {
    public enum Desktop {
        public static let paper = 0xFBFAF8
        public static let darkPaper = 0x1F1E1C
        public static let ink = 0x21201E
        public static let darkInk = 0xF2F1EE
        public static let capsule = 0x211F1B
    }

    public static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 0.96) : Color(red: 0.14, green: 0.13, blue: 0.11)
    }

    public static func paper(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 0.095) : Color(red: 0.98, green: 0.97, blue: 0.94)
    }

    public static let activity = Color(red: 0.13, green: 0.125, blue: 0.11)
    public static let capsuleInk = Color.white
}

public enum MorseBrand {
    public static let dot: CGFloat = 8
    public static let gap: CGFloat = 3
    public static let head = CGSize(width: 25, height: 18.5)
    public static let titleGap: CGFloat = 8
}

/// The same rounded Allo as the Mac navigation, scaled with the system text size.
public struct MorseWordmark<Mark: View>: View {
    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 21
    @Environment(\.legibilityWeight) private var legibility
    private let mark: Mark

    public init(@ViewBuilder mark: () -> Mark) {
        self.mark = mark()
    }

    private var font: Font {
        let axes: [Int: CGFloat] = [
            0x77676874: legibility == .bold ? 700 : 500,  // wght
            0x524F4E44: 75,  // ROND
            0x6F70737A: 14,  // opsz
        ]
        let attributes: [CFString: Any] = [
            kCTFontNameAttribute: "AlloVariable-Regular", kCTFontVariationAttribute: axes,
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    }

    public var body: some View {
        HStack(spacing: MorseBrand.titleGap) {
            mark
            Text("Morse").tracking(-0.45).font(font)
                .accessibilityAddTraits(.isHeader)
        }
    }
}
