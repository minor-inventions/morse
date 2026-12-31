import Foundation
import MorseTextCore

public enum SettingsPresentation {
    public static let sidebar = items("sidebar")
    public static let footer = items("footer")

    public enum Label: String, Sendable {
        case vocabulary, remove, duplicate, invalid, cleanup, speech, dictation, mic
    }

    public struct WordItem: Identifiable, Sendable {
        public enum ID: String, Sendable { case spoken, spelling, add }
        public let id: ID
        public let label: String
    }

    public static let word: [WordItem] = items("word").compactMap { key, label in
        WordItem.ID(rawValue: key).map { WordItem(id: $0, label: label) }
    }

    private static let labels = Dictionary(uniqueKeysWithValues: items("labels"))

    public static func label(_ id: Label) -> String {
        labels[id.rawValue] ?? id.rawValue
    }

    public static func duplicate(_ phrase: String) -> String {
        label(.duplicate).replacingOccurrences(of: "{phrase}", with: phrase)
    }

    private static func items(_ section: String) -> [(String, String)] {
        var result = Core.with(section) { bytes, size in
            Core.result("settings", room: 512) { morse_text_settings(bytes, size, $0, $1) }
        }
        return result?.list { ($0.string(), $0.string()) } ?? []
    }

    public static func wordReady(said: String, written: String) -> Bool {
        Core.with(said) { phrase, count in
            Core.with(written) { spelling, size in
                morse_text_word_ready(phrase, count, spelling, size) == 1
            }
        }
    }
}
