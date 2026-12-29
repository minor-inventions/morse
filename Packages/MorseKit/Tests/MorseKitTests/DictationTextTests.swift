import MorseContext
import MorseCore
import MorseSpeech
import MorseText
import Testing

@testable import MorseDictation

/// Exercise the same spelling, near-miss and rule stages as a real dictation.
/// Only the speech model is a fixture.
func written(
    _ text: String, names: WordList = .empty, in place: Place = .terminal,
    words: WordList = .empty, nearMisses: Bool = true
) async throws -> String {
    let pipeline = Pipeline(speech: FixedSpeech(text: text), starter: .starter, words: words, nearMisses: nearMisses)
    let result = try await pipeline.run(testTone, context: Context(place: place, words: names), mode: .dictate)
    guard case .paste(let output) = result.outcome else {
        Issue.record("Expected a paste, got \(result.outcome)")
        return ""
    }
    return output
}

@Suite struct DictationTextTests {
    @Test(
        "Bracketed text belongs to the speaker, even if a bracket never closes",
        arguments: [
            "Return rows[indexes[2]].map(format).",
            "Publish (after QA [including iOS]) tomorrow.",
            "Keep [draft and the rest of the sentence.",
            "Try fetch( with an extra argument.",
            "Write ] before the closing ).",
            "Check flags[BLANK_AUDIO] and [music].",
        ])
    func literalBrackets(text: String) {
        #expect(Transcript.clean(text) == text)
    }

    @Test("Only freestanding model markers disappear")
    func noise() {
        #expect(Transcript.clean(" [BLANK_AUDIO]  retry(3) (keyboard clicking) now ") == "retry(3) now")
    }

    @Test("A browser gets prose spellings and boost terms, including in a coding chat")
    func browser() {
        let browser = FrontApp(name: "Safari", bundleID: "com.apple.Safari")
        let pipeline = Pipeline(speech: FixedSpeech(text: ""), starter: .starter)
        let words = pipeline.words(for: Context(frontApp: browser))
        let text = "Our local host can use state grants to study home brew. Type script titles here."
        #expect(words.spell(text) == text)
        #expect(words.spell("Use effect estimates. Don't cherry pick.") == "Use effect estimates. Don't cherry pick.")
        #expect(words.spell("Open git hub for the a p i docs.") == "Open GitHub for the API docs.")
        #expect(words.spell("Check config dot json.") == "Check config.json.")
        #expect(words.spell("Watch the green dot go by.") == "Watch the green dot go by.")
        let terms = ParakeetSpeech.boostTerms(for: words)
        #expect(terms.contains("git hub"))
        #expect(!terms.contains("use state"))
        #expect(!terms.contains("local host"))
    }

    @Test("Only the built-in defaults are restricted")
    func priority() {
        let mine = WordList(parsing: "local host -> Local Host")
        let project = WordList(parsing: "local host -> local_host")
        let pipeline = Pipeline(speech: FixedSpeech(text: ""), starter: .starter, words: mine)
        for place in Place.allCases {
            let words = pipeline.words(for: Context(place: place, words: project))
            #expect(words.spell("local host") == "Local Host")
            #expect(ParakeetSpeech.boostTerms(for: words).contains("local host"))
        }
        for place in Place.code {
            let words = pipeline.words(for: Context(place: place))
            #expect(words.spell("use state and type script") == "useState and TypeScript")
            #expect(ParakeetSpeech.boostTerms(for: words).contains("use state"))
        }
    }

    @Test(
        "A leading spoken dot needs no stem, and written dots keep their separators",
        arguments: [
            ("Dot env dot local, then restart.", ".env.local, then restart."),
            ("dot git ignore", ".gitignore"),
            ("dot rs", ".rs"),
            ("dot e n v", ".env"),
            ("Read .env and .gitignore.", "Read .env and .gitignore."),
            ("cat ~/.env", "cat ~/.env"),
            ("Keep `.env` literal.", "Keep `.env` literal."),
            ("test dot swift", "test.swift"),
        ])
    func dots(text: String, expected: String) {
        #expect(WordList.starter.spell(text) == expected)
    }

    @Test(
        "Descriptions of operators and keys stay literal, members and paths still join",
        arguments: [
            ("Calculate u dot product v.", "Calculate u dot product v."),
            ("Compare both scalar dot products.", "Compare both scalar dot products."),
            ("Check cart dot subtotal.", "Check cart.subtotal."),
            ("Press the forward slash key twice.", "Press the forward slash key twice."),
            ("Find the slash command.", "Find the slash command."),
            ("Try slash preview.", "Try /preview."),
            ("Read src slash main dot rs.", "Read src/main.rs."),
            ("keys slash key", "keys/key"),
        ])
    func symbols(text: String, expected: String) async throws {
        #expect(try await written(text) == expected)
    }

    @Test(
        "Spoken initials are narrow and only for editors and terminals",
        arguments: [
            ("Review the P r, please.", "Review the PR, please."),
            ("P R", "PR"),
            ("Fix CI CD before lunch.", "Fix CI/CD before lunch."),
            ("The c I c D job is green.", "The CI/CD job is green."),
            ("The CICD pipeline is down.", "The CI/CD pipeline is down."),
            ("Open a p r for CI CD.", "Open a PR for CI/CD."),
        ])
    func initials(text: String, expected: String) async throws {
        for place in [Place.terminal, .codeEditor] {
            #expect(try await written(text, in: place) == expected)
        }
        #expect(try await written(text, in: .aiChat) == text)
        #expect(try await written(text, in: .prose) == text)
    }

    @Test(
        "Keep literal names, command arguments and quoted text as written",
        arguments: [
            "git checkout CICD",
            "git merge CICD",
            "Open CICD",
            "gh pr review P R",
            "gh p r create",
            "Run echo P R",
            "cat CI CD",
            "Check src/CICD.yml and CICD.md",
            "Keep the cicd, json and ssh files.",
            "Use the file named CICD",
            "Print `review the P R today`.",
            "Set the label to \"our CI CD job\".",
            "Use 'the P R number' here.",
            "Open --CICD and --tag CICD",
        ])
    func literals(text: String) async throws {
        #expect(try await written(text) == text)
    }

    @Test("Initials never override a listed spelling, even a deliberate identity mapping")
    func listedInitials() async throws {
        let mine = WordList(parsing: "p r -> p r\nci cd -> CiCd")
        #expect(try await written("Review the p r for ci cd", words: mine) == "Review the p r for CiCd")
        let project = WordList(parsing: "cicd -> ci_cd")
        let context = Context(place: .codeEditor, words: project)
        let pipeline = Pipeline(speech: FixedSpeech(text: ""), starter: .starter)
        let spelled = pipeline.words(for: context).revise("The CICD pipeline")
        #expect(CodeWords.standard.apply(to: spelled, in: context.place).text == "The ci_cd pipeline")
    }

    @Test(
        "A bounded explicit cue names two to four words in code places",
        arguments: [
            ("Camel case session expiry", "sessionExpiry"),
            ("camelCase thumbnail URL", "thumbnailURL"),
            ("Lower camel case retry budget.", "retryBudget."),
            ("Name it camel case fetch user profile.", "Name it fetchUserProfile."),
            ("camel case count pending jobs, then stop.", "countPendingJobs, then stop."),
        ])
    func cue(text: String, expected: String) async throws {
        for place in Place.code { #expect(try await written(text, in: place) == expected) }
        #expect(try await written(text, in: .prose) == text)
    }

    @Test(
        "Discussion, unbounded speech and literal identifiers are not case cues",
        arguments: [
            "Is it camel case or snake case?",
            "camel case versus snake case",
            "camel case identifier",
            "Camel case naming conventions",
            "camel case for web services",
            "camel case server port and retry count",
            "camelCase means joining words",
            "Explain camel case token count",
            "Use camel case token count.",
            "camel case zero retry limit error label",
            "camel case some/file",
            "camel case sample file.swift",
            "echo camel case draft title",
            "set state",
            "get userId",
        ])
    func discussion(text: String) async throws {
        #expect(try await written(text) == text)
    }
}
