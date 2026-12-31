import Foundation
import Testing

@testable import MorseSearch

@Suite struct AppSearchTests {
    private func app(
        _ name: String, _ info: [String: Any] = [:], summary: String? = nil, running: Bool = false, used: Double? = nil,
        in folder: String = "/Applications"
    ) -> InstalledApp {
        InstalledApp(
            url: URL(fileURLWithPath: "\(folder)/\(name).app"), info: info, summary: summary, running: running,
            lastUsed: used.map(Date.init(timeIntervalSince1970:)))
    }
    private func names(_ typed: String, _ apps: [InstalledApp]) -> [String] {
        AppSearch.named(typed, in: apps).map(\.name)
    }
    private func described(_ typed: String, _ apps: [InstalledApp], _ scores: @escaping AppSearch.Scores)
        async throws -> [String]
    {
        try await AppSearch.described(typed, in: apps, scores: scores).map(\.name)
    }

    @Test("A typed name finds the app: whole, its start, or the start of a later word, in that order")
    func named() {
        let apps = ["Calculator", "Calendar", "Script Editor", "Google Chrome", "Cal"].map { app($0) }
        #expect(names("cal", apps) == ["Cal", "Calculator", "Calendar"])
        #expect(names("Calculator", apps) == ["Calculator"])
        #expect(names("chrome", apps) == ["Google Chrome"])
        #expect(names("culator", apps).isEmpty)
        #expect(names("missing", apps).isEmpty)
    }

    @Test("Nothing typed, or a single letter, suggests no apps, but an app can be called one letter")
    func tooShort() {
        let apps = [app("Calculator"), app("Vitamin C"), app("R"), app("Statistics", ["CFBundleDisplayName": "S"])]
        for typed in ["", " ", "c", "open "] { #expect(names(typed, apps).isEmpty, "\(typed)") }
        #expect(names("r", apps) == ["R"])
        #expect(names("open S", apps) == ["Statistics"])
    }

    @Test("An app's own name comes before another app that only goes by it, even a running one")
    func collisions() {
        let shared = ["Chorus", "Cadence"].map { app($0, ["CFBundleName": "Music Player"], running: true, used: 100) }
        #expect(names("open Music Player", shared) == ["Cadence", "Chorus"])
        #expect(names("open Music Player", shared + [app("Music Player")]) == ["Music Player", "Cadence", "Chorus"])
        // The same goes for the names Morse adds itself.
        #expect(
            names("GitHub", [app("GitHub Desktop", running: true), app("GitHub")]) == ["GitHub", "GitHub Desktop"])
        #expect(names("Claude Code", [app("Claude", running: true), app("Claude Code")]) == ["Claude Code", "Claude"])
    }

    @Test("Typing an app's name exactly finds it first, even when the name has a word Morse skips")
    func literal() {
        let unarchiver = [app("Extractor", ["CFBundleName": "Unarchiver"], running: true), app("The Unarchiver")]
        for typed in ["The Unarchiver", "open the unarchiver"] {
            #expect(names(typed, unarchiver) == ["The Unarchiver", "Extractor"], "\(typed)")
        }
        #expect(names("unarchiver", unarchiver) == ["Extractor", "The Unarchiver"])
        let windows = [app("Parallels", ["CFBundleName": "Windows"], running: true), app("Windows App")]
        for typed in ["Windows App", "launch Windows App"] {
            #expect(names(typed, windows) == ["Windows App", "Parallels"], "\(typed)")
        }
        #expect(names("My Notes", [app("Notes", running: true), app("My Notes")]) == ["My Notes", "Notes"])
        let scanners = [app("Scanner", running: true, used: 2), app("Open Scanner", used: 1)]
        #expect(names("Open Scanner", scanners) == ["Open Scanner", "Scanner"])
        #expect(names("scanner", scanners) == ["Scanner", "Open Scanner"])
    }

    @Test("Said as people say it: open, the, my, app, other names and accents")
    func phrasing() {
        let apps = [
            app("Microsoft Outlook"), app("Visual Studio Code"), app("ChatGPT"), app("Claude"), app("GitHub Desktop"),
            app("PDF Expert"), app("Overtone", ["CFBundleDisplayName": "Mélodie"]),
        ]
        for (typed, name) in [
            ("open the Outlook app", "Microsoft Outlook"), ("VS Code", "Visual Studio Code"),
            ("vscode", "Visual Studio Code"),
            ("launch chat gpt", "ChatGPT"), ("Claude Code", "Claude"), ("github", "GitHub Desktop"),
            ("PDF Expert", "PDF Expert"), ("melodie", "Overtone"),
        ] {
            #expect(names(typed, apps) == [name], "\(typed)")
        }
    }

    @Test("Two copies are both listed, the running one first, and four is the most")
    func ties() {
        let copies = [app("Example"), app("Example", running: true, in: "/Users/test/Applications")]
        #expect(AppSearch.named("example", in: copies).map(\.running) == [true, false])
        let used = [app("Note A", used: 100), app("Note B", used: 200)]
        #expect(names("note", used) == ["Note B", "Note A"])
        #expect(names("example", (1...9).map { app("Example \($0)") }).count == 4)
    }

    @Test("A description finds the clear match, and close ones with running and recent apps first")
    func descriptions() async throws {
        let apps = [app("TablePlus"), app("Preview", used: 100), app("Keynote", used: 200)]
        let request = "launch my database manager"
        let strong: AppSearch.Scores = { query, descriptions in
            #expect(query == request)
            return descriptions.map { $0.hasPrefix("TablePlus") ? 0.81 : 0.65 }
        }
        #expect(try await described(request, apps, strong) == ["TablePlus"])
        #expect(
            try await described("app for making slide decks", apps) { _, _ in [0.79, 0.81, 0.80] }
                == ["Keynote", "Preview", "TablePlus"])
    }

    @Test("Weak or broken scores find nothing, and only a description asks the model")
    func unreliable() async throws {
        let apps = [app("TablePlus"), app("Preview")]
        for scores in [[Float.nan, 0.9], [0.42, 0.42], [0.9]] as [[Float]] {
            #expect(try await described("database manager", apps) { _, _ in scores }.isEmpty)
        }
        for typed in ["receipts", "Preview", "tax return from last year", "a"] {
            _ = try await described(typed, apps) { _, _ in
                Issue.record("Asked the model about \(typed)")
                return [0.9, 0.9]
            }
        }
        #expect(try await described("database manager", []) { _, _ in [] }.isEmpty)
    }

    @Test("Any app can match from its own metadata, even beyond the first 21")
    func ownWords() async throws {
        let apps = (1...35).map { app("Example \($0)") } + [app("Folio", summary: "Organize the books in your library")]
        let found = try await described("open the app where I organize my books", apps) { _, descriptions in
            #expect(descriptions.count == 36)
            return descriptions.map { $0.contains("books") ? 0.82 : 0.47 }
        }
        #expect(found == ["Folio"])
    }

    @Test("An app that's gone since the list was made isn't opened")
    @MainActor func gone() async {
        #expect(await app("Example", ["CFBundleIdentifier": "org.test.gone"], in: "/nonexistent").open() == false)
    }
}
