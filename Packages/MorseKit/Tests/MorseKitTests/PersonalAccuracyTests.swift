import Foundation
import MorseContext
import MorseCore
import MorseText
import Testing

@testable import MorseDictation
@testable import MorseSpeech

@Suite struct PersonalAccuracyTests {
    @Test func rankVisibleNames() {
        let project = WordList(
            entries: [.init(said: "active panel", written: "ActivePanel")]
                + (0..<500).map { WordList.Entry(said: "project item \($0)", written: "ProjectItem\($0)") })
        let nearby = WordList(parsing: "active panel -> activePanel\nvoice model -> VoiceModel")
        let names = Context.ranked(project: project, nearby: nearby)
        let words = names.adding(WordList(parsing: "voice model -> VoiceMODEL\ncustom name -> CustomName"))
        let boosted = ParakeetSpeech.boostTerms(for: words)
        #expect(boosted.count == 100)
        #expect(boosted.suffix(3) == ["active panel", "voice model", "custom name"])
        #expect(words.spell("active panel voice model") == "ActivePanel VoiceMODEL")
    }

    @Test func editorTools() {
        let raw = "T three code live kit embedding gema"
        #expect(
            WordList.starter.filteringAmbiguousPhrases(in: .codeEditor).spell(raw) == "T3 Code LiveKit EmbeddingGemma")
        #expect(WordList.starter.filteringAmbiguousPhrases(in: .prose).spell(raw) == raw)
    }

    @Test func projectName() throws {
        let home = TestFolder()
        try home.write("Red Project/.git/config")
        try home.write("Downloads/.git/config")
        try FileManager.default.createSymbolicLink(
            at: home.url.appendingPathComponent("Link"),
            withDestinationURL: home.url.appendingPathComponent("Red Project"))
        #expect(ProjectLookup.t3Folder(named: "Red Project", home: home.url)?.lastPathComponent == "Red Project")
        for invalid in ["Downloads", "../Red Project", "Link", ".git", "missing", ""] {
            #expect(ProjectLookup.t3Folder(named: invalid, home: home.url) == nil)
        }
    }

    @Test func voiceSave() async throws {
        let text = "Morse, remember that spelling."
        let pipeline = Pipeline(speech: FixedSpeech(text: text))
        for place in [Place.prose, .codeEditor, .terminal] {
            for eligible in [true, false] {
                let output = try await pipeline.run(
                    [Float](repeating: 0.1, count: Audio.shortest), prepared: PreparedContext(Context(place: place)),
                    mode: .dictate, followUp: eligible)
                #expect(output.intent == (eligible && place != .terminal ? .rememberSpelling : nil))
            }
        }
        #expect(FollowUp.Intent.route("Remember that spelling.", in: .codeEditor) == nil)
    }
}
