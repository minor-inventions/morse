import CoreGraphics
import Foundation
import MorseLocator

/// One thing Morse draws while it talks, as the model wrote it inline in its answer
/// (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md): `[[circle "Export button"]]`,
/// `[[circle 12 "Export button"]]`, `[[arrow "Export button" "then Export"]]`, `[[clear]]`.
/// The brain names things the way they show on screen and the `Locator` finds them
/// (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md); v2's `[[circle 21]]` and
/// `[[point @640,212]]` still parse.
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
        /// A thing named the way it shows on screen ("Export button"), with the element
        /// number the brain saw it under when it gave one.
        case described(String, element: Int?)

        /// What the `Locator` is asked to find.
        public var reference: Reference {
            switch self {
            case .element(let id): Reference(element: id)
            case .pixel(let x, let y): Reference(pixel: CGPoint(x: x, y: y))
            case .described(let description, let id): Reference(description, element: id)
            }
        }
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

    /// The longest description kept.
    public static let longestDescription = 120

    /// `[[…]]`'s inside, or nil when it isn't a mark Morse draws: an unknown kind, no
    /// target, a label with no words. Lenient about what models tend to add (`circle: 21`,
    /// `#21`, extra spaces, curly quotes), strict about everything else.
    ///
    /// A quoted part is a description, except that an arrow's or a label's last quoted part
    /// is its words when it has a number, a spot or a second quoted part to point at.
    public init?(parsing body: String) {
        let tokens = Self.tokens(body)
        guard let first = tokens.first, !first.quoted else { return nil }
        let name = first.text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        guard let kind = Kind(rawValue: name) else { return nil }
        if kind == .clear {
            guard tokens.count == 1 else { return nil }
            self.init(.clear)
            return
        }
        var number: Int?
        var spot: Target?
        var quoted: [String] = []
        for token in tokens.dropFirst() {
            let text = token.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if token.quoted {
                guard !text.isEmpty else { return nil }
                quoted.append(text)
            } else if number == nil, spot == nil, let target = Self.target(text) {
                if case .element(let id) = target { number = id } else { spot = target }
            } else {
                return nil
            }
        }
        let wordy = kind == .arrow || kind == .label
        var description: String?
        var text: String?
        switch (wordy, quoted.count) {
        case (_, 0): break
        case (false, 1): description = quoted[0]
        case (true, 1):
            if number != nil || spot != nil || kind == .label { text = quoted[0] } else { description = quoted[0] }
        case (true, 2):
            description = quoted[0]
            text = quoted[1]
        default: return nil
        }
        if kind == .label, text == nil { return nil }
        if let words = text {
            text = words.count > Self.longestText ? String(words.prefix(Self.longestText - 1)) + "…" : words
        }
        let target: Target
        if let description {
            target = .described(String(description.prefix(Self.longestDescription)), element: number)
        } else if let number {
            target = .element(number)
        } else if let spot {
            target = spot
        } else {
            return nil
        }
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

    /// Words, with "quoted words" (straight or curly quotes) kept as one and marked quoted.
    static func tokens(_ body: String) -> [(text: String, quoted: Bool)] {
        var tokens: [(text: String, quoted: Bool)] = []
        var current = ""
        var quoted = false
        for character in body {
            if character == "\"" || character == "“" || character == "”" {
                if quoted {
                    tokens.append((current, true))
                    current = ""
                } else if !current.isEmpty {
                    tokens.append((current, false))
                    current = ""
                }
                quoted.toggle()
            } else if character.isWhitespace, !quoted {
                if !current.isEmpty { tokens.append((current, false)) }
                current = ""
            } else {
                current.append(character)
            }
        }
        if quoted { return [] }  // An unclosed quote: malformed.
        if !current.isEmpty { tokens.append((current, false)) }
        return tokens
    }
}
