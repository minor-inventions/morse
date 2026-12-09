import CoreGraphics
import Foundation

/// One thing Morse draws while it talks, as the model wrote it inline in its answer
/// (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md): `[[circle 21]]`,
/// `[[arrow 12 "then Export"]]`, `[[point @640,212]]`, `[[clear]]`.
public struct Mark: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable {
        case point, circle, highlight, underline, arrow, label, clear
    }

    /// What a mark is drawn on.
    public enum Target: Sendable, Equatable {
        /// A numbered element from what Morse read through Accessibility.
        case element(Int)
        /// A spot in the picture Morse sent, in its pixels, top-left origin. Only when a
        /// picture was sent, and only as the fallback when no element fits.
        case pixel(x: Double, y: Double)
    }

    public var kind: Kind
    public var target: Target?
    /// An arrow's or label's words.
    public var text: String?

    public init(_ kind: Kind, _ target: Target? = nil, text: String? = nil) {
        self.kind = kind
        self.target = target
        self.text = text
    }

    /// The most characters a label shows; longer ones are cut with "…".
    public static let longestText = 40

    /// `[[…]]`'s inside, or nil when it isn't a mark Morse draws: an unknown kind, a
    /// missing or malformed target, a label with no words. Lenient about what models
    /// tend to add (`circle: 21`, `#21`, extra spaces), strict about everything else.
    public init?(parsing body: String) {
        let words = Self.words(body)
        guard let first = words.first else { return nil }
        let name = first.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        guard let kind = Kind(rawValue: name) else { return nil }
        if kind == .clear {
            guard words.count == 1 else { return nil }
            self.init(.clear)
            return
        }
        guard words.count >= 2, words.count <= 3, let target = Self.target(words[1]) else { return nil }
        var text: String?
        if words.count == 3 {
            guard kind == .arrow || kind == .label else { return nil }
            let trimmed = words[2].split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !trimmed.isEmpty else { return nil }
            text = trimmed.count > Self.longestText ? String(trimmed.prefix(Self.longestText - 1)) + "…" : trimmed
        }
        if kind == .label, text == nil { return nil }
        self.init(kind, target, text: text)
    }

    /// `21`, `#21` or `@640,212`.
    static func target(_ word: String) -> Target? {
        if word.hasPrefix("@") {
            let numbers = word.dropFirst().split(separator: ",", omittingEmptySubsequences: false)
            guard numbers.count == 2, let x = Double(numbers[0]), let y = Double(numbers[1]),
                x.isFinite, y.isFinite, x >= 0, y >= 0
            else { return nil }
            return .pixel(x: x, y: y)
        }
        let digits = word.hasPrefix("#") ? String(word.dropFirst()) : word
        guard digits.allSatisfy(\.isASCII), let id = Int(digits), id > 0 else { return nil }
        return .element(id)
    }

    /// Words, with "quoted words" (straight or curly quotes) kept as one.
    static func words(_ body: String) -> [String] {
        var words: [String] = []
        var current = ""
        var quoted = false
        for character in body {
            if character == "\"" || character == "“" || character == "”" {
                if quoted {
                    words.append(current)
                    current = ""
                } else if !current.isEmpty {
                    words.append(current)
                    current = ""
                }
                quoted.toggle()
            } else if character.isWhitespace, !quoted {
                if !current.isEmpty { words.append(current) }
                current = ""
            } else {
                current.append(character)
            }
        }
        if quoted { return [] }  // An unclosed quote: malformed.
        if !current.isEmpty { words.append(current) }
        return words
    }
}
