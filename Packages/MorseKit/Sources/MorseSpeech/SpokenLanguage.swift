import Foundation

/// A language Cohere Nano can listen for.
public enum SpokenLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case arabic = "ar"
    case chinese = "zh"
    case dutch = "nl"
    case french = "fr"
    case german = "de"
    case greek = "el"
    case italian = "it"
    case japanese = "ja"
    case korean = "ko"
    case polish = "pl"
    case portuguese = "pt"
    case spanish = "es"
    case vietnamese = "vi"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .english: "English"
        case .arabic: "Arabic"
        case .chinese: "Chinese"
        case .dutch: "Dutch"
        case .french: "French"
        case .german: "German"
        case .greek: "Greek"
        case .italian: "Italian"
        case .japanese: "Japanese"
        case .korean: "Korean"
        case .polish: "Polish"
        case .portuguese: "Portuguese"
        case .spanish: "Spanish"
        case .vietnamese: "Vietnamese"
        }
    }
}

/// An engine told which language to listen for, without loading anything again.
protocol PicksLanguage: SpeechToText {
    /// `language` is a two-letter code.
    func speaking(_ language: String) -> any SpeechToText
}
