import MorseDictation
import MorseDo
import MorseSpeech
import MorseText

/// The words the assistant listens harder for: the names of the apps on this Mac and the
/// user's own words. Here they only steer the speech model on the Mac.
public struct AssistantWords: Sendable {
    /// What the word checker listens for. The user's words come last, so they win and are kept
    /// when there are too many.
    let list: WordList
    private let user: WordList

    public init(apps: [String], user: WordList) {
        list = WordList(entries: apps.map { .init(said: $0, written: $0) }).adding(user)
        self.user = user
    }

    /// The words for one take, while they are still being read. The user's own come from two small
    /// files, so they are there long before the apps.
    public struct Lookup: Sendable {
        let user: Task<WordList, Never>
        let all: Task<AssistantWords, Never>
    }

    /// Reads the apps and the user's words now, and gets the word checker ready while the user is
    /// still talking.
    public static func lookUp(
        user: UserWords, speech: any SpeechToText,
        apps: @escaping @Sendable () async -> [String] = { await MacWorkspace().spokenAppNames() }
    ) -> Lookup {
        let user = Task.detached { user.load() }
        let all = Task.detached {
            let words = AssistantWords(apps: await apps(), user: await user.value)
            await words.prepare(speech)
            return words
        }
        return Lookup(user: user, all: all)
    }

    /// The take's text. After a quick tap the app names may not be ready. A request is never held up for
    /// them, and the user's spellings still apply.
    public static func transcribe(
        _ samples: [Float], with speech: any SpeechToText, words lookup: Lookup
    ) async throws -> String {
        guard let words = await Context.ready(lookup.all, within: longestWait) else {
            let text = try await speech.transcribe(samples)
            return await lookup.user.value.spell(text)
        }
        return try await words.transcribe(samples, with: speech)
    }

    static let longestWait: Duration = .milliseconds(100)

    public func prepare(_ speech: any SpeechToText) async { await speech.prepare(words: list) }

    /// Only the user's words are respelled: an app's name is often a plain word too ("take notes").
    public func transcribe(_ samples: [Float], with speech: any SpeechToText) async throws -> String {
        user.spell(try await speech.transcribe(samples, words: list))
    }
}
