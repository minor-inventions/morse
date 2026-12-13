import Foundation
import MorseContext
import MorseCore
import MorsePipeline
import MorseSpeech
import Synchronization
import Testing

private struct Heard: SpeechToText {
    let name = "Fake"
    let text: String
    func transcribe(_ samples: [Float]) async throws -> String { text }
}

private let speech = (0..<16_000).map { Float(sin(Double($0) / 10)) * 0.1 }
private let terminal = FrontApp(name: "Terminal", bundleID: "com.apple.Terminal", pid: 1)
private let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes", pid: 1)
/// What a terminal might show while someone works on Morse.
private let screen = """
    ⏺ Read(Packages/MorseKit/Sources/MorseSpeech/ParakeetSpeech.swift)
      ⎿ Read 120 lines
    The FluidAudio models load once in ParakeetSpeech.load, then Transcript.clean runs.
    $ git status
    modified: App/AppModel/AppModel+Dictation.swift, project.yml and fyi.savi.morse settings
    Set API_KEY, e.g. in the .env file. It works. Then run it again.
    """

@Suite struct NearbyNamesTests {
    @Test("Code names on screen are found; ordinary words, sentences and abbreviations aren't")
    func names() {
        let found = Set(NearbyNames.names(in: screen))
        for name in [
            "ParakeetSpeech.swift", "FluidAudio", "ParakeetSpeech.load", "Transcript.clean", "project.yml",
            "fyi.savi.morse", "API_KEY", "MorseKit", "MorseSpeech",
        ] {
            #expect(found.contains(name), "\(name)")
        }
        for word in ["Read", "models", "git", "status", "e.g", "works", "Then", "It", "modified", "Packages"] {
            #expect(!found.contains(word), "\(word)")
        }
    }

    @Test("Names on screen become how they're said")
    func words() {
        let list = NearbyNames.words(in: screen)
        let written = Dictionary(list.entries.map { ($0.said, $0.written) }, uniquingKeysWith: { $1 })
        #expect(written["fluid audio"] == "FluidAudio")
        #expect(written["parakeet speech"] == "ParakeetSpeech")
        #expect(written["transcript dot clean"] == "Transcript.clean")
    }

    @Test("A terminal's context gets the names near the cursor")
    func lookUpInTerminal() async {
        let context = await Context.lookUp(terminal, with: ProjectLookup(table: NoProcesses()), nearby: { screen })
        #expect(context.words.entries.contains { $0.written == "FluidAudio" })
    }

    @Test("Switching to a spoken question cancels a pending dictation lookup before it reads the field")
    func cancelledLookup() async {
        let read = Counter()
        let context = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await Context.lookUp(terminal, with: ProjectLookup(table: NoProcesses())) {
                read.add()
                return screen
            }
        }.value
        #expect(read.count == 0)
        #expect(context.words.entries.isEmpty)
    }

    @Test("The project's names win over the screen's, and the nearest name on screen wins over a farther one")
    func whoWins() {
        let screen = NearbyNames.words(in: "app_model.py first, then AppModel.swift near the cursor")
        #expect(screen.spell("app model dot pie") == "app_model.py")
        let project = WordList(entries: [.init(said: "app model", written: "APP_MODEL")])
        #expect(screen.adding(project).spell("the app model") == "the APP_MODEL")
        #expect(NearbyNames.words(in: "app_model first, then AppModel").spell("the app model") == "the AppModel")
    }

    @Test("In a prose app the field isn't read at all")
    func notInProse() async {
        let read = Counter()
        let context = await Context.lookUp(
            notes, with: ProjectLookup(table: NoProcesses()),
            nearby: {
                read.add()
                return screen
            })
        #expect(context.words.entries.isEmpty)
        #expect(read.count == 0)
    }

    @Test("Names on screen spell what was said, and the code-words stage does the rest")
    func pipeline() async throws {
        let context = Context(frontApp: terminal, words: NearbyNames.words(in: screen))
        let result = try await Pipeline(speech: Heard(text: "fluid audio loads it and the speech to text protocol"))
            .run(speech, context: context, mode: .dictate)
        #expect(result.outcome == .paste("FluidAudio loads it and the SpeechToText protocol"))
    }

    @Test("In a prose app code words are left as said")
    func proseUntouched() async throws {
        let said = "open app model dot swift and the speech to text protocol"
        let result = try await Pipeline(speech: Heard(text: said))
            .run(speech, context: Context(frontApp: notes), mode: .dictate)
        #expect(result.outcome == .paste(said))
    }
}

private struct NoProcesses: ProcessTable {
    func all() -> [RunningProcess] { [] }
    func executable(of pid: Int32) -> String? { nil }
    func arguments(of pid: Int32) -> [String] { [] }
    func workingDirectory(of pid: Int32) -> URL? { nil }
}

private final class Counter: Sendable {
    private let value = Mutex(0)
    func add() { value.withLock { $0 += 1 } }
    var count: Int { value.withLock { $0 } }
}
