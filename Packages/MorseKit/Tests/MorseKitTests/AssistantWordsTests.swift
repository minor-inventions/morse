import Foundation
import MorseDictation
import MorseText
import Testing

@testable import MorseDo
@testable import MorseShell
@testable import MorseSpeech

@Suite struct AssistantWordsTests {
    private let store = TestFolder()

    private actor Speech: SpeechToText {
        nonisolated let name = "Fake"
        let reply: String
        private(set) var listenedFor: WordList?
        private(set) var prepared: WordList?
        init(_ reply: String) { self.reply = reply }
        func transcribe(_ samples: [Float]) async throws -> String { reply }
        func transcribe(_ samples: [Float], words: WordList) async throws -> String {
            listenedFor = words
            return reply
        }
        func prepare(words: WordList) async { prepared = words }
    }

    private func app(_ name: String, id: String) -> InstalledApp {
        InstalledApp(url: URL(fileURLWithPath: "/Applications/\(name).app"), info: ["CFBundleIdentifier": id])
    }

    @Test(
        "An app is listened for by the name people say, and Apple's everyday words never are",
        arguments: [
            ("Slack", "com.tinyspeck.slackmacgap", "Slack"), ("zoom.us", "us.zoom.xos", "zoom"),
            ("1Password 7", "com.agilebits.onepassword7", "1Password"),
            ("T3 Code (Beta)", "com.t3tools.t3code", "T3 Code"),
            ("Clock", "com.apple.clock", nil), ("Mail", "com.apple.mail", nil),
        ] as [(String, String, String?)])
    func spokenNames(name: String, id: String, said: String?) {
        #expect(app(name, id: id).spokenName == said)
    }

    @Test("The speech model listens for apps and the user's words, and only the user's words are respelled")
    func listens() async throws {
        try store.write("words.txt", "shivon -> Siobhan\n")
        let speech = Speech("message shivon and cut her some slack")
        let lookup = AssistantWords.lookUp(user: UserWords(folder: store.url), speech: speech) { ["Slack"] }
        _ = await lookup.all.value
        let text = try await AssistantWords.transcribe(testTone, with: speech, words: lookup)
        #expect(text == "message Siobhan and cut her some slack")
        let listened = try #require(await speech.listenedFor)
        #expect(listened.entries.map(\.said) == ["slack", "shivon"])
        #expect(await speech.prepared == listened)
    }

    @Test("A quick tap doesn't wait for the app list and still spells the user's words")
    func quickTap() async throws {
        try store.write("words.txt", "shivon -> Siobhan\n")
        let speech = Speech("message shivon")
        let lookup = AssistantWords.lookUp(user: UserWords(folder: store.url), speech: speech) {
            // timing-ok: a list that never comes; the test only needs it to be unfinished.
            try? await Task.sleep(for: .seconds(60))
            return ["Slack"]
        }
        defer { lookup.all.cancel() }
        #expect(try await AssistantWords.transcribe(testTone, with: speech, words: lookup) == "message Siobhan")
        #expect(await speech.listenedFor == nil)
    }
}
