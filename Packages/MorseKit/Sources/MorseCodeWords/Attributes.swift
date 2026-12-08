import Foundation
import MorseCore

/// Attributes and decorators said with "at", where the name isn't an English
/// word after "at": "mark it at published" → `@Published`, "at dataclass" →
/// `@dataclass`. The rules stage already writes "the at state wrapper" and the
/// starter list "at main actor"; this takes the ones said without "the".
enum Attributes {
    /// How each name is written. Only names that don't follow "at" in English.
    static let written: [String: String] = [
        "published": "@Published", "observable": "@Observable", "escaping": "@escaping",
        "dataclass": "@dataclass", "staticmethod": "@staticmethod", "classmethod": "@classmethod",
        "sendable": "@Sendable", "autoclosure": "@autoclosure", "inlinable": "@inlinable",
        "testable": "@testable", "mainactor": "@MainActor", "objc": "@objc", "override": "@Override",
        "stateobject": "@StateObject", "observedobject": "@ObservedObject", "binding": "@Binding",
        "environmentobject": "@EnvironmentObject", "appstorage": "@AppStorage", "bindable": "@Bindable",
    ]

    /// Words before "at" that make it the preposition: "look at published work".
    static let notBefore: Set<String> = [
        "look", "looks", "looking", "looked", "glance", "point", "points", "aim", "aimed", "stare", "arrive",
        "arrived", "priced", "sold", "available", "released", "good", "bad", "great", "best", "even", "not",
    ]

    private static let pattern = try! NSRegularExpression(  // A fixed pattern; CodeWordsTests run it.
        pattern: #"(?i)(?<![A-Za-z0-9_@])at (?:"# + written.keys.sorted { $0.count > $1.count }.joined(separator: "|")
            + #")(?![A-Za-z0-9_])"#)

    static func edits(_ text: String) -> [Edit] {
        TextRules.edits(pattern, in: text) { match, before in
            let previous = before.split(separator: " ").last.map { $0.lowercased() } ?? ""
            guard !notBefore.contains(previous) else { return nil }
            let name = String(match[0].dropFirst(3)).lowercased()
            return written[name]
        }
    }

    /// "curl -x post" → `curl -X POST`: curl's method flag is a capital X, and
    /// the method after it is written in capitals.
    static func httpMethods(_ text: String) -> [Edit] {
        TextRules.edits(curl, in: text) { match, _ in
            let written = match[1] + "-X " + match[2].uppercased()
            return written == match[0] ? nil : written
        }
    }

    private static let curl = try! NSRegularExpression(  // A fixed pattern; CodeWordsTests run it.
        pattern: #"(?i)\b(curl(?: [^ ]+)*? )-x (get|post|put|patch|delete|head|options)\b"#)
}
