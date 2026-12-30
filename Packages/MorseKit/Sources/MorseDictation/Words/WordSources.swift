import Foundation
import MorseText

extension WordList {
    /// Some starter phrases double as everyday English. Filter before the
    /// word checker hears them and before adding project or user spellings.
    public func filteringAmbiguousPhrases(in place: Place) -> WordList {
        guard place == .prose else { return self }
        return WordList(entries: entries.filter { !Self.codeOnly.contains($0.said) })
    }

    private static let codeOnly = Set(starterCode.entries.map(\.said))
    private static let starterCode = shipped("starter-code-words")

    /// Common developer words, shipped with Morse on every platform.
    public static let starter = starterCode.adding(shipped("starter-words"))

    private static func shipped(_ name: String) -> WordList {
        guard let url = Bundle.module.url(forResource: name, withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return .empty }
        return WordList(parsing: text)
    }
}

/// Somewhere words come from. Read again on every dictation, so edits apply
/// to the next one without a restart.
public protocol WordSource: Sendable {
    func load() -> WordList
}

extension WordList: WordSource {
    public func load() -> WordList { self }
}

/// A word list kept in a plain text file the user edits.
public struct WordFile: WordSource {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// A missing or unreadable file is an empty list: dictation never fails over it.
    public func load() -> WordList {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return .empty }
        return WordList(parsing: text)
    }

    /// Writes a short how-to so the user has a file to open. Leaves an existing file alone.
    public func createIfMissing() throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.template.write(to: url, atomically: true, encoding: .utf8)
    }

    static let template = """
        # Your words for Morse. One per line: how you say it, an arrow, how it's written.
        # Spell letters out with spaces ("g h"), and say "dot" for a dot.
        # Changes apply to your next dictation. Lines starting with "# " are notes.
        #
        # use effect -> useEffect
        # app model dot swift -> AppModel.swift

        """
}
