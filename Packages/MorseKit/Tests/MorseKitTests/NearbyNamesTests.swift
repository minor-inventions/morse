import Foundation
import MorseContext
import MorseSpeech
import MorseText
import Synchronization
import Testing

@testable import MorseDictation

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
    @Test(
        "Window spellings yield to commands, paths, flags and identifiers",
        arguments: [
            ("dash dash json", "JSON", "--json"), ("--json", "JSON", "--json"),
            ("git status", "git-status(1)", "git status"), ("output underscore json", "JSON", "output_json"),
            ("src slash api slash users", "API", "src/api/users"), ("base underscore url", "URL", "base_url"),
        ])
    func syntaxWithHints(_ input: String, _ visible: String, _ expected: String) async throws {
        let pipeline = Pipeline(speech: FixedSpeech(text: input), starter: .starter)
        for label in ["", visible] {
            var prepared = PreparedContext(Context(frontApp: terminal))
            prepared.includeLabels(.window(label))
            let result = try await pipeline.run(testTone, prepared: prepared, mode: .dictate)
            #expect(result.outcome == .paste(expected))
        }
    }

    @Test("Window spelling preserves a spoken question and its undo draft")
    func questionWithHints() async throws {
        let input = "Can we use react query? Question mark."
        let pipeline = Pipeline(speech: FixedSpeech(text: input), starter: .starter)
        var prepared = PreparedContext(Context(frontApp: notes))
        prepared.includeLabels(.window("react-query"))
        let result = try await pipeline.run(
            testTone, prepared: prepared, mode: .dictate, allowInlineEdit: true)
        #expect(result.outcome == .paste("Can we use react-query?"))
        #expect(result.beforeCorrection == "Can we use react-query? Question mark.")
        #expect(!pipeline.words(for: prepared.context).entries.contains { $0.written == "react-query" })
    }

    @Test("A personal spelling still wins when window text collides with it")
    func userBeatsLabel() async throws {
        var prepared = PreparedContext(Context(frontApp: notes))
        prepared.includeLabels(.window("react-query"))
        let pipeline = Pipeline(
            speech: FixedSpeech(text: "react query"), words: WordList(parsing: "react query -> My Tool"))
        let result = try await pipeline.run(testTone, prepared: prepared, mode: .dictate)
        #expect(result.outcome == .paste("My Tool"))
    }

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
        let context = await Context.lookUp(
            terminal, with: ProjectLookup(table: NoProcesses()), nearby: { screen })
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

    @Test("Prose uses distinctive window spellings only for this take and keeps code rules off")
    func proseWindow() async throws {
        let pipeline = Pipeline(speech: FixedSpeech(text: "open whispr with fluid audio and use state funds"))
        var prepared = await pipeline.prepare(Context(frontApp: notes))
        prepared.includeLabels(.window("FluidAudio OpenWhispr Send Message useState"))
        let result = try await pipeline.run(testTone, prepared: prepared, mode: .dictate)
        #expect(result.outcome == .paste("OpenWhispr with FluidAudio and use state funds"))
        let next = try await pipeline.run(testTone, context: Context(frontApp: notes), mode: .dictate)
        #expect(next.outcome == .paste("open whispr with fluid audio and use state funds"))
    }

    @Test("A version visible only in a code field is a temporary exact spelling")
    func codeField() async {
        let context = await Context.lookUp(
            terminal, with: ProjectLookup(table: NoProcesses()), nearby: { "Qwen3" })
        #expect(context.windowWords.spell("qwen 3") == "Qwen3")
        #expect(context.words.entries.isEmpty)
    }

    @Test("Code-only field names also get a take-local checker")
    func codeOnlyLifetime() async {
        let context = await Context.lookUp(
            terminal, with: ProjectLookup(table: NoProcesses()), nearby: { "Transcript.clean" })
        #expect(context.windowWords.entries.isEmpty)
        #expect(!context.words.entries.isEmpty)
        #expect(context.hasNearbyNames)
        let next = await Context.lookUp(terminal, with: ProjectLookup(table: NoProcesses()))
        #expect(!next.hasNearbyNames)
    }

    @Test("Field names in code share one take-local checker. Labels stay out of recognition")
    func checkLifetime() async throws {
        let pipeline = Pipeline(speech: HintProbe())
        let context = await Context.lookUp(
            terminal, with: ProjectLookup(table: NoProcesses()),
            nearby: { "Transcript.clean" })
        var prepared = await pipeline.prepare(context)
        prepared.includeLabels(.window("OpenWhispr"))
        let result = try await pipeline.run(testTone, prepared: prepared, mode: .dictate)
        #expect(result.outcome == .paste("OpenWhispr"))
        #expect(TakeVocabulary.current == nil)
    }

    @Test("Names on screen spell what was said, and the code-words stage does the rest")
    func pipeline() async throws {
        let context = Context(frontApp: terminal, words: NearbyNames.words(in: screen))
        let result = try await Pipeline(
            speech: FixedSpeech(text: "fluid audio loads it and the speech to text protocol")
        )
        .run(testTone, context: context, mode: .dictate)
        #expect(result.outcome == .paste("FluidAudio loads it and the SpeechToText protocol"))
    }

    @Test("In a prose app code words are left as said")
    func proseUntouched() async throws {
        let said = "open app model dot swift and the speech to text protocol"
        let result = try await Pipeline(speech: FixedSpeech(text: said))
            .run(testTone, context: Context(frontApp: notes), mode: .dictate)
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

private final class HintProbe: SpeechToText {
    let name = "probe"
    private let warmed = Mutex<TakeVocabulary?>(nil)

    func prepare(words: WordList) async {
        warmed.withLock { $0 = TakeVocabulary.current }
    }

    func transcribe(_ samples: [Float]) async throws -> String { "" }

    func transcribe(_ samples: [Float], words: WordList) async throws -> String {
        let scope = try #require(TakeVocabulary.current)
        let same = warmed.withLock { $0 === scope }
        #expect(same)
        #expect(words.spell("open whispr") == "open whispr")
        return "open whispr"
    }
}
