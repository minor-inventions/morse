import Foundation

extension SpokenTask {
    /// Only for a fresh Do it take. A review answer must reach the running task verbatim.
    public static func correctedOpen(_ text: String) -> String {
        let replacement = /(?i)(open ([a-z]+))[,.]? +(?:actually|no),? +(open ([a-z]+))[.!]?/
        guard let match = text.wholeMatch(of: replacement),
            directApp(match.1, name: match.2), directApp(match.3, name: match.4)
        else { return text }
        return String(match.3)
    }

    // QuickCommand accepts guesses at app names. Don't discard words on a guess.
    private static func directApp(_ command: Substring, name: Substring) -> Bool {
        let apps = [
            "calculator", "calendar", "contacts", "finder", "mail", "maps", "messages", "music",
            "notes", "photos", "preview", "reminders", "safari", "textedit",
        ]
        guard apps.contains(name.lowercased()), case .direct(.app) = QuickCommand.parse(String(command))
        else { return false }
        return true
    }
}
