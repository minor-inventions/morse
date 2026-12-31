import MorseSpeech
import MorseText

extension Pipeline {
    /// `text` without "um"s where people write sentences, in English only. In a terminal or an editor
    /// "um" could be part of a command or a name. A take that was only "um" comes back empty.
    func withoutUms(_ text: String, place: Place, listed: WordList) -> String {
        guard [.prose, .aiChat].contains(place), speech.language == nil || speech.language == "en",
            let without = EnglishHesitations.removed(
                from: text, overall: speech.language == nil ? EnglishHesitations.language(of: text) : .english)
        else { return text }
        let sounds = Set(
            text.split(separator: " ").map(String.init).filter(Hesitations.isSound)
                .map { $0.lowercased().filter(\.isLetter) })
        // "Hmm." on its own is a reply.
        if without.isEmpty, sounds.contains(where: { $0.first == "h" }) { return text }
        let isListed = listed.entries.contains { entry in
            entry.said.split(separator: " ").contains { sounds.contains(String($0)) }
        }
        return isListed ? text : without
    }
}
