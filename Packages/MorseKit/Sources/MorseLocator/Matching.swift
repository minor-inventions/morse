import Foundation

/// How well a piece of screen text matches what the brain called a thing: pure, so every
/// rule is a test. Words are compared folded (case, accents, "…"), so "Export…" is
/// "export", and a word one letter off still counts, since text recognition misreads.
public enum Matching {
    /// The kinds of thing a description can name ("the Export *button*"), and the
    /// Accessibility roles each covers.
    public enum Kind: String, Sendable, CaseIterable {
        case button, field, checkbox, menu, tab, link, image, heading, text, row, slider

        /// Words that name this kind.
        var words: Set<String> {
            switch self {
            case .button: ["button", "buttons", "btn"]
            case .field: ["field", "box", "input", "textbox", "searchbox", "bar"]
            case .checkbox: ["checkbox", "checkboxes", "toggle", "switch", "tickbox"]
            case .menu: ["menu", "dropdown", "popup", "picker", "selector"]
            case .tab: ["tab", "tabs"]
            case .link: ["link", "links", "hyperlink"]
            case .image: ["icon", "image", "picture", "logo", "symbol", "avatar"]
            case .heading: ["heading", "header", "title", "headline"]
            case .text: ["line", "message", "error", "warning", "label", "text", "sentence", "paragraph", "note"]
            case .row: ["row", "item", "entry", "file", "folder"]
            case .slider: ["slider", "scrubber", "stepper", "knob"]
            }
        }

        /// Kinds that are controls, which a label beside them names.
        var isControl: Bool { [.button, .field, .checkbox, .menu, .slider].contains(self) }

        /// The roles (without "AX") this kind fits.
        var roles: Set<String> {
            switch self {
            case .button: ["Button", "PopUpButton", "MenuButton", "Image", "Link", "RadioButton", "DisclosureTriangle"]
            case .field: ["TextField", "SearchField", "TextArea", "ComboBox"]
            case .checkbox: ["CheckBox", "Switch", "Toggle"]
            case .menu: ["PopUpButton", "MenuButton", "ComboBox", "MenuItem", "Menu"]
            case .tab: ["RadioButton", "Tab", "TabGroup", "Button"]
            case .link: ["Link"]
            case .image: ["Image", "Button"]
            case .heading: ["Heading", "StaticText"]
            case .text: ["StaticText", "TextArea", "TextField", "Cell", "Heading"]
            case .row: ["Row", "Cell", "StaticText", "OutlineRow"]
            case .slider: ["Slider", "Incrementor", "ValueIndicator"]
            }
        }
    }

    /// Words that say nothing about which thing: dropped from a description.
    static let filler: Set<String> = [
        "the", "a", "an", "of", "on", "in", "at", "to", "for", "that", "which", "says", "said", "saying", "reads",
        "labeled", "labelled", "called", "named", "titled", "with", "this", "here", "there", "its", "it", "one",
        "and", "near", "next", "top", "bottom", "left", "right", "corner", "under", "above", "below",
        // Where something is, not what it is.
        "sidebar", "toolbar", "column", "panel", "pane", "window", "page", "screen", "dialog", "list", "table",
        "section",
    ]

    /// Folded words: lower case, no accents, split on anything not a letter or digit.
    /// Apostrophes join ("don't" is "dont"); "…" and "..." go.
    public static func words(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var words: [String] = []
        var current = ""
        for character in folded {
            if character.isLetter || character.isNumber {
                current.append(character)
            } else if character == "'" || character == "’" {
                continue
            } else if !current.isEmpty {
                words.append(current)
                current = ""
            }
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    /// A description read once: its words, the same without kind or filler words, and the
    /// kinds it named.
    public struct Query: Sendable, Equatable {
        public var all: [String]
        public var name: [String]
        public var kinds: Set<Kind>

        public init(_ description: String) {
            all = Matching.words(description)
            var kinds: Set<Kind> = []
            var name: [String] = []
            for word in all {
                if let kind = Kind.allCases.first(where: { $0.words.contains(word) }) {
                    kinds.insert(kind)
                } else if !Matching.filler.contains(word) {
                    name.append(word)
                }
            }
            self.kinds = kinds
            self.name = name
        }

        public var isEmpty: Bool { all.isEmpty }
    }

    /// Two words the same, allowing for a misread letter in longer ones.
    static func same(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let shorter = min(a.count, b.count)
        guard shorter >= 5 else { return false }
        let allowed = shorter >= 8 ? 2 : 1
        guard abs(a.count - b.count) <= allowed else { return false }
        return distance(Array(a), Array(b), limit: allowed) <= allowed
    }

    /// Edit distance, giving up past `limit`.
    static func distance(_ a: [Character], _ b: [Character], limit: Int) -> Int {
        var previous = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var row = [i] + Array(repeating: 0, count: b.count)
            var best = row[0]
            for j in 1...max(b.count, 1) where !b.isEmpty {
                row[j] = min(previous[j] + 1, row[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                best = min(best, row[j])
            }
            if best > limit { return limit + 1 }
            previous = row
        }
        return previous[b.count]
    }

    /// Where `needle` runs, word for word, inside `hay`: the first index, or nil.
    public static func run(of needle: [String], in hay: [String]) -> Int? {
        guard !needle.isEmpty, needle.count <= hay.count else { return nil }
        for start in 0...(hay.count - needle.count)
        where zip(needle, hay[start..<start + needle.count]).allSatisfy({ same($0, $1) }) {
            return start
        }
        return nil
    }

    /// How well `text` matches `words`, 0 to 1. `partial`: what to give when the words run
    /// inside a longer text, which depends on whether the caller can box just those words.
    public static func score(_ words: [String], against text: [String], partial: (Int, Int) -> Double) -> Double {
        guard !words.isEmpty, !text.isEmpty else { return 0 }
        if words.count == text.count, run(of: words, in: text) == 0 {
            return words == text ? 1 : 0.95
        }
        var best = 0.0
        if run(of: words, in: text) != nil { best = partial(words.count, text.count) }
        // The text inside the description: "Export" for "Export as PDF button".
        if run(of: text, in: words) != nil {
            let share = Double(text.count) / Double(words.count)
            if share >= 0.5 { best = max(best, 0.45 + 0.4 * share) }
        }
        // Most of the words, in any order.
        var unused = text
        var found = 0
        for word in words {
            if let index = unused.firstIndex(where: { same(word, $0) }) {
                unused.remove(at: index)
                found += 1
            }
        }
        let recall = Double(found) / Double(words.count)
        let precision = Double(found) / Double(text.count)
        if recall >= 0.5, found > 0 { best = max(best, 0.85 * 2 * recall * precision / (recall + precision)) }
        return best
    }

    /// The best of the description with and without its kind and filler words.
    public static func score(_ query: Query, against text: [String], partial: (Int, Int) -> Double) -> Double {
        var best = score(query.all, against: text, partial: partial)
        if !query.name.isEmpty, query.name != query.all {
            best = max(best, score(query.name, against: text, partial: partial))
        }
        return best
    }

    /// How a role fits the kinds a description named: a small push either way.
    public static func roleFit(_ role: String, kinds: Set<Kind>) -> Double {
        guard !kinds.isEmpty, !role.isEmpty else { return 0 }
        if kinds.contains(where: { $0.roles.contains(role) }) { return 0.08 }
        return -0.1
    }
}
