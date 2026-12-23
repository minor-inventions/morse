import MorseDictation
import MorseDo
import MorseSpeech

/// The words the assistant listens harder for: the names of the apps on this Mac and the
/// user's own words. They steer the speech model on the Mac and go nowhere else.
public struct AssistantWords: Sendable {
    /// What the word checker listens for. The user's words come last, so they win and are kept
    /// when there are too many.
    let list: WordList
    private let user: WordList

    public init(apps: [String], user: WordList) {
        list = WordList(entries: apps.map { .init(said: $0, written: $0) }).adding(user)
        self.user = user
    }

    /// Reads the apps and the user's words now, and gets the word checker ready while the user is
    /// still talking.
    public static func lookUp(
        user: UserWords, speech: any SpeechToText,
        apps: @escaping @Sendable () async -> [String] = { await MacWorkspace().spokenAppNames() }
    ) -> Task<AssistantWords, Never> {
        Task.detached {
            let words = AssistantWords(apps: await apps(), user: user.load())
            await words.prepare(speech)
            return words
        }
    }

    /// The take's text. After a quick tap the words may not be ready: a request is never held up for them.
    public static func transcribe(
        _ samples: [Float], with speech: any SpeechToText, words lookup: Task<AssistantWords, Never>
    ) async throws -> String {
        guard let words = await Context.ready(lookup, within: longestWait) else {
            return try await speech.transcribe(samples)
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
