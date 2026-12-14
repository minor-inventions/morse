import AppKit
import Foundation
import Testing

@testable import MorseCodeWords
@testable import MorseContext
@testable import MorseCore
@testable import MorsePipeline

private let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
private let cursor = FrontApp(name: "Cursor", bundleID: "com.todesktop.230313mzl4w4u92", pid: 300)
private let vsCode = FrontApp(name: "Code", bundleID: "com.microsoft.VSCode", pid: 300)
private let xcode = FrontApp(name: "Xcode", bundleID: "com.apple.dt.Xcode", pid: 300)
private let sublime = FrontApp(name: "Sublime Text", bundleID: "com.sublimetext.4", pid: 300)
private let noProcesses = FakeProcesses(fakes: [])

private func file(_ path: String) -> URL { URL(fileURLWithPath: home + "/" + path) }
private func path(_ path: String) -> String { home + "/" + path }

/// A lookup whose front window is `window`, with every folder counted as a repository
/// unless `repositories` names them.
private func lookup(
    _ window: EditorWindow?, support: URL = URL(fileURLWithPath: "/nonexistent"),
    repositories: Set<String>? = nil
) -> ProjectLookup {
    ProjectLookup(
        table: noProcesses,
        isRepository: { folder in repositories.map { $0.contains(folder.path) } ?? true },
        window: { _ in window }, applicationSupport: support)
}

@Suite struct EditorProjectTests {
    @Test("Editors look up a project, like terminals and the Claude app", arguments: [cursor, vsCode, xcode, sublime])
    func editorsLookUp(_ app: FrontApp) {
        #expect(ProjectLookup.looksUp(app))
    }

    @Test("The file the editor window shows gives the project folder")
    func documentGivesFolder() {
        let window = EditorWindow(document: file("morse/App/AppModel/AppModel.swift"), title: "AppModel.swift")
        #expect(lookup(window).folder(for: xcode)?.path == path("morse/App/AppModel"))
    }

    @Test("A document outside a repository, home or a guarded folder gives nothing")
    func documentOutsideRepository() {
        let notes = EditorWindow(document: file("notes/todo.txt"), title: "todo.txt")
        #expect(lookup(notes, repositories: []).folder(for: vsCode) == nil)
        let tmp = EditorWindow(document: URL(fileURLWithPath: "/tmp/x/a.swift"), title: "a.swift")
        #expect(lookup(tmp).folder(for: vsCode) == nil)
        let documents = EditorWindow(document: file("Documents/app/a.swift"), title: "a.swift")
        #expect(lookup(documents).folder(for: vsCode) == nil)
    }

    @Test("No window, or a window with neither a document nor a path, gives nothing")
    func nothingToGoOn() {
        #expect(lookup(nil).folder(for: cursor) == nil)
        #expect(lookup(EditorWindow(document: nil, title: "Welcome")).folder(for: cursor) == nil)
    }

    @Test("A path in the window title gives the folder, when there's no document")
    func titlePath() {
        let window = EditorWindow(document: nil, title: "~/morse/App/AppModel.swift (morse) - Sublime Text")
        #expect(lookup(window).folder(for: sublime)?.path == path("morse/App"))
        let absolute = EditorWindow(document: nil, title: "AppModel.swift — \(home)/morse/App/AppModel.swift")
        #expect(lookup(absolute).folder(for: sublime)?.path == path("morse/App"))
    }

    @Test("Only editors get a project from their window: a terminal's still comes from its processes")
    func onlyEditors() {
        let window = EditorWindow(document: file("morse/App/AppModel.swift"), title: nil)
        #expect(lookup(window).folder(for: finderTerminal) == nil)
        let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes", pid: 300)
        #expect(lookup(window).folder(for: notes) == nil)
        #expect(!ProjectLookup.looksUp(notes))
    }
}

/// A VS Code-style Application Support folder with workspaces it has opened.
private struct Support {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("morse-support-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    /// A workspace `app` ("Cursor", "Code") opened, last used `age` seconds ago.
    func opened(_ app: String, _ json: String, age: TimeInterval = 0) throws {
        let folder = url.appendingPathComponent("\(app)/User/workspaceStorage/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try json.write(to: folder.appendingPathComponent("workspace.json"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: folder.path)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

@Suite struct EditorWorkspaceTests {
    @Test("With no file open, Cursor's workspace is found by the folder name in its title")
    func workspaceByTitle() throws {
        let support = try Support()
        defer { support.remove() }
        try support.opened("Cursor", #"{"folder":"file://\#(home)/morse"}"#)
        try support.opened("Cursor", #"{"folder":"file://\#(home)/savi-portfolio"}"#)
        let window = EditorWindow(document: nil, title: "Cursor Agent — morse")
        #expect(lookup(window, support: support.url).folder(for: cursor)?.path == path("morse"))
    }

    @Test("A folder open with no file: the title is the folder's name alone")
    func titleIsFolderName() throws {
        let support = try Support()
        defer { support.remove() }
        try support.opened("Cursor", #"{"folder":"file://\#(home)/morse"}"#)
        #expect(
            lookup(EditorWindow(document: nil, title: "morse"), support: support.url).folder(for: cursor)?.path
                == path("morse"))
    }

    @Test("Past the cap on workspaces read, the newest are kept")
    func capKeepsNewest() throws {
        let support = try Support()
        defer { support.remove() }
        for index in 0..<ProjectLookup.mostWorkspaces {
            try support.opened("Code", #"{"folder":"file://\#(home)/old/morse\#(index)"}"#, age: 3600)
        }
        try support.opened("Code", #"{"folder":"file://\#(home)/morse"}"#, age: 1)
        let window = EditorWindow(document: nil, title: "Welcome — morse")
        #expect(lookup(window, support: support.url).folder(for: vsCode)?.path == path("morse"))
    }

    @Test("Two workspaces with the same name: the one used last wins")
    func sameNameNewestWins() throws {
        let support = try Support()
        defer { support.remove() }
        try support.opened("Code", #"{"folder":"file://\#(home)/old/morse"}"#, age: 3600)
        try support.opened("Code", #"{"folder":"file://\#(home)/code/morse"}"#, age: 10)
        let window = EditorWindow(document: nil, title: "Welcome — morse")
        #expect(lookup(window, support: support.url).folder(for: vsCode)?.path == path("code/morse"))
    }

    @Test("Folder names with spaces and %-escapes, and a dirty-file mark, still match")
    func escapedNames() throws {
        let support = try Support()
        defer { support.remove() }
        try support.opened("Code", #"{"folder":"file://\#(home)/my%20app"}"#)
        let window = EditorWindow(document: nil, title: "● notes.md — my app")
        #expect(lookup(window, support: support.url).folder(for: vsCode)?.path == path("my app"))
    }

    @Test("A multi-root workspace file gives the folder it's in")
    func workspaceFile() throws {
        let support = try Support()
        defer { support.remove() }
        try support.opened("Code", #"{"workspace":"file://\#(home)/morse/morse.code-workspace"}"#)
        let window = EditorWindow(document: nil, title: "Welcome — morse (Workspace)")
        #expect(lookup(window, support: support.url).folder(for: vsCode)?.path == path("morse"))
    }

    @Test("Another editor's workspaces aren't used, and no name in the title gives nothing")
    func otherEditorsWorkspaces() throws {
        let support = try Support()
        defer { support.remove() }
        try support.opened("Code", #"{"folder":"file://\#(home)/morse"}"#)
        let window = EditorWindow(document: nil, title: "Cursor Agent — morse")
        #expect(lookup(window, support: support.url).folder(for: cursor) == nil)
        let untitled = EditorWindow(document: nil, title: "Untitled-1")
        #expect(lookup(untitled, support: support.url).folder(for: vsCode) == nil)
    }

    @Test("The document wins over the title's workspace")
    func documentFirst() throws {
        let support = try Support()
        defer { support.remove() }
        try support.opened("Code", #"{"folder":"file://\#(home)/morse"}"#)
        let window = EditorWindow(document: file("other/Sources/a.swift"), title: "a.swift — morse")
        #expect(lookup(window, support: support.url).folder(for: vsCode)?.path == path("other/Sources"))
    }
}

/// This repository, as an editor would have it open.
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

// Share the repository scan without blocking a worker for each editor.
@Suite(.serialized) struct EditorDictationTests {
    /// One scan of the repo for all three editors: the cache is shared.
    static let words: ProjectWords = {
        var scanner = ProjectScanner()
        scanner.timeLimit = .seconds(5)  // the whole repo, even on a busy Mac
        return ProjectWords(scanner: scanner, freshFor: .seconds(600))
    }()

    /// The text stages after the lookup, as `FileTailsTests` runs them.
    private func written(_ text: String, names: WordList, in place: Place) -> String {
        let spelled = WordList.starter.adding(names).revise(text)
        let matched = NearMisses(names: names).apply(to: spelled, in: place)
        let ruled = TextRules.standard.apply(to: matched, in: place)
        return CodeWords.standard.apply(to: ruled, in: place).text
    }

    @Test(
        "With this repo open in Cursor, VS Code or Xcode, \"open app modal dot switch\" is AppModel.swift",
        arguments: [cursor, vsCode, xcode])
    func appModelInEditor(_ editor: FrontApp) async {
        let open = EditorWindow(
            document: repository.appendingPathComponent("Packages/MorseKit/Sources/MorseCore/WordList.swift"),
            title: "WordList.swift — morse")
        let lookup = ProjectLookup(table: noProcesses, words: Self.words, window: { _ in open })
        let context = await Context.lookUp(editor, with: lookup)
        #expect(context.place == .codeEditor)
        #expect(context.words.entries.contains { $0.written == "AppModel.swift" })
        #expect(written("open app modal dot switch", names: context.words, in: context.place) == "open AppModel.swift")
        #expect(written("open app model dot swift", names: context.words, in: context.place) == "open AppModel.swift")
    }

    @Test("Before: an editor with no project gets no AppModel.swift from \"app modal dot switch\"")
    func withoutProject() async {
        let context = await Context.lookUp(cursor, with: lookup(nil))
        #expect(context.words.entries.isEmpty)
        #expect(written("open app modal dot switch", names: context.words, in: .codeEditor) != "open AppModel.swift")
    }
}

/// Live against a running editor, with this repository open in it: off unless
/// `MORSE_LIVE_EDITOR` names the editor's bundle ID, e.g.
/// `MORSE_LIVE_EDITOR=com.apple.dt.Xcode just test --filter EditorLive`. Reads the editor's
/// real window through Accessibility and scans with the app's own limits (250 ms). Nothing
/// is typed into the editor.
@Suite struct EditorLiveTests {
    static let bundleID = ProcessInfo.processInfo.environment["MORSE_LIVE_EDITOR"]

    @Test(.enabled(if: bundleID != nil)) @MainActor
    func runningEditor() async throws {
        let running = try #require(
            NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == Self.bundleID },
            "\(Self.bundleID ?? "") isn't running")
        let editor = FrontApp(
            name: running.localizedName ?? "", bundleID: Self.bundleID, pid: running.processIdentifier)
        let lookup = ProjectLookup()
        let started = ContinuousClock.now
        let found = await lookup.lookUp(editor)
        let took = started.duration(to: .now)
        let (folder, words) = try #require(found, "no project found in the editor's front window")
        print("live: \(Self.bundleID!) → \(folder.lastPathComponent), \(words.entries.count) names in \(took)")
        #expect(ProjectScanner.mainRepository(of: folder) == ProjectScanner.mainRepository(of: repository))
        let context = await Context.lookUp(editor, with: lookup)
        for heard in ["open app model dot swift", "open app modal dot switch"] {
            let spelled = WordList.starter.adding(context.words).revise(heard)
            let matched = NearMisses(names: context.words).apply(to: spelled, in: context.place)
            let ruled = TextRules.standard.apply(to: matched, in: context.place)
            let text = CodeWords.standard.apply(to: ruled, in: context.place).text
            print("live: \"\(heard)\" → \"\(text)\"")
            #expect(text == "open AppModel.swift")
        }
    }
}
