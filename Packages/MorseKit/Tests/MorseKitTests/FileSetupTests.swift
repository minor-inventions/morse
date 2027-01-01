import Foundation
import Testing

@testable import MorseSearch

@MainActor @Suite(.timeLimit(.minutes(1))) struct FileSetupTests {
    let store = TestFolder()
    var home: URL { store.url.appending(path: "Home").standardizedFileURL }
    var directory: URL { store.url.appending(path: "Search") }

    @Test("Setup preselects existing folders and projects without indexing until confirmation")
    func suggestions() async throws {
        let standard = ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music"]
        for folder in standard { _ = try store.write("Home/" + folder + "/note.md", "puffin") }
        _ = try store.write("Home/Developer/Atlas/Package.swift")
        _ = try store.write("Home/Projects/Group/Orchard/.git/config")
        _ = try store.write("Home/Developer/node_modules/Hidden/package.json")
        _ = try store.write("Home/Developer/Not a project/readme.md")
        _ = try store.write("Home/Extra/notes.txt")
        var draft = FileSetup(home: home)
        #expect(draft.folders.map(\.url.lastPathComponent) == standard)
        #expect(draft.count == 8)
        #expect(draft.projects.map(\.url.lastPathComponent).sorted() == ["Atlas", "Orchard"])
        #expect(draft.projects.allSatisfy { $0.selected })
        let files = LocalFiles(directory: directory)
        #expect(files.folders.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        draft.folders[0].selected = false
        draft.projects[0].selected = false
        draft.add(home.appending(path: "Extra"))
        #expect(files.start(draft))
        await files.wait()
        #expect(files.folders.count == 7)
        #expect(try await files.search("puffin").count == 5)
        #expect(try await files.search("project").count == 1)
        let reopened = LocalFiles(directory: directory)
        #expect(reopened.folders == files.folders)
        #expect(reopened.projects == [draft.projects[1].url])
        draft.photos = true
        draft.deselectAll()
        #expect(!draft.photos && draft.count == 0)
        #expect(!reopened.start(FileSetup(home: home)))
        #expect(reopened.folders == files.folders)
    }

    @Test("An empty selection and symlinked defaults cannot grant access")
    func empty() throws {
        _ = try store.write("Outside/secret.txt")
        _ = try store.write("Home/Music/song.mp3")
        try FileManager.default.createSymbolicLink(
            at: home.appending(path: "Desktop"), withDestinationURL: store.url.appending(path: "Outside"))
        var setup = FileSetup(home: home)
        #expect(setup.folders.map(\.url.lastPathComponent) == ["Music"])
        setup.folders[0].selected = false
        let files = LocalFiles(directory: directory)
        #expect(!files.start(setup))
        #expect(files.folders.isEmpty)
    }

    @Test("Adding a covered folder clears a previous error without rescanning or bypassing an exclusion")
    func coveredFolder() async throws {
        let kept = try store.write("Home/Documents/Kept/note.txt").deletingLastPathComponent()
        let skipped = try store.write("Home/Documents/Skipped/note.txt").deletingLastPathComponent()
        let files = LocalFiles(directory: directory)
        files.add(home.appending(path: "Documents"))
        files.add(skipped, excluding: true)
        await files.wait()
        let revision = files.revision
        files.add(skipped)
        #expect(files.invalidFolder)
        files.add(kept)
        #expect(!files.invalidFolder)
        #expect(files.revision == revision)
        #expect(files.folders.count == 1)
        #expect(files.exclusions.map(\.path) == [skipped.resolvingSymlinksInPath().path])
    }

    @Test("A selected folder includes nested projects until excluded, including after a restart")
    func nested() async throws {
        _ = try store.write("Home/Documents/Notes.md", "lilac")
        _ = try store.write("Home/Documents/Orchard/package.json")
        _ = try store.write("Home/Documents/Orchard/plans.md", "magnolia")
        let files = LocalFiles(directory: directory)
        #expect(files.start(FileSetup(home: home)))
        await files.wait()
        let project = try #require(try await files.search("Orchard project").first)
        #expect(try await files.search("magnolia").count == 1)
        _ = try store.write("Home/Documents/Orchard/new.md", "azalea")
        files.changed([project.url])
        await files.wait()
        #expect(try await files.search("azalea").count == 1)
        files.add(project.url, excluding: true)
        await files.wait()
        #expect(try await files.search("magnolia").isEmpty)
        let reopened = LocalFiles(directory: directory)
        reopened.refreshIfIdle()
        await reopened.wait()
        #expect(try await reopened.search("azalea").isEmpty)
        #expect(try await reopened.search("lilac").count == 1)
    }

    @Test("An unchecked project stays excluded even when its parent is added")
    func uncheckedProject() async throws {
        _ = try store.write("Home/Developer/Atlas/Package.swift")
        _ = try store.write("Home/Developer/Atlas/notes.md", "saffron")
        _ = try store.write("Home/Developer/other.md", "cinnamon")
        var draft = FileSetup(home: home)
        try #require(draft.projects.count == 1)
        draft.projects[0].selected = false
        draft.add(home.appending(path: "Developer"))
        let files = LocalFiles(directory: directory)
        #expect(files.start(draft))
        await files.wait()
        #expect(try await files.search("saffron").isEmpty)
        #expect(try await files.search("cinnamon").count == 1)
        let reopened = LocalFiles(directory: directory)
        #expect(reopened.exclusions.map(\.path) == [draft.projects[0].url.path])
    }

    @Test("Project indexing skips common credentials, Git data, dependencies, build output and caches")
    func projectFilters() async throws {
        let root = "Home/Developer/Atlas/"
        _ = try store.write(root + "Readme.md", "starling")
        for path in [
            ".git/config", ".env", ".env.local", "id_ed25519", "id_rsa", "private.key", "cert.pem",
            "credentials.json", "secrets.txt", "node_modules/a/readme.md", "Pods/b/data.md",
            "vendor/package/info.txt", "build/result.txt", "dist/a.txt", "DerivedData/file.txt",
            "target/debug/file.txt", "__pycache__/test.txt", "cache/index.txt", "venv/bin/test.txt",
        ] {
            _ = try store.write(root + path, "canary")
        }
        let files = LocalFiles(directory: directory)
        files.useEncoder(
            FileEncoder(
                revision: "sample",
                documents: { rows in
                    #expect(rows.allSatisfy { !$0.contains("canary") })
                    return rows.map { _ in [1] }
                }, query: { _ in [0] }))
        #expect(files.start(FileSetup(home: home)))
        await files.wait()
        #expect(files.status == .ready(2))
        #expect(try await files.search("starling").count == 1)
        var names: [String] = []
        try FileDatabase(directory: directory).read { item, _ in names.append(item.url.lastPathComponent) }
        #expect(names.sorted() == ["Atlas", "Readme.md"])
    }

    @Test("Directory events update affected trees, preserve other results and respect pause and exclusions")
    func changes() async throws {
        let original = try store.write("Home/Downloads/Inbox/original.md", "sunfish")
        _ = try store.write("Home/Downloads/Private/skip.md", "seahorse")
        _ = try store.write("Home/Documents/other.md", "otter")
        let files = LocalFiles(directory: directory)
        #expect(files.start(FileSetup(home: home)))
        let inbox = home.appending(path: "Downloads/Inbox").standardizedFileURL
        let other = home.appending(path: "Documents").standardizedFileURL
        let hidden = home.appending(path: "Downloads/Private")
        files.add(hidden, excluding: true)
        await files.wait()
        try FileManager.default.removeItem(at: original)
        _ = try store.write("Home/Downloads/Inbox/new.md", "penguin")
        _ = try store.write("Home/Documents/other.md", "dolphin")
        files.changed([inbox, hidden])
        await files.wait()
        #expect(try await files.search("sunfish").isEmpty)
        #expect(try await files.search("seahorse").isEmpty)
        #expect(try await files.search("penguin").count == 1)
        #expect(try await files.search("otter").count == 1)
        files.changed([other])
        files.changed([inbox])
        await files.wait()
        #expect(try await files.search("dolphin").count == 1)
        files.togglePause()
        _ = try store.write("Home/Documents/added.md", "porpoise")
        files.changed(nil)
        await files.wait()
        #expect(try await files.search("porpoise").isEmpty)
        files.togglePause()
        await files.wait()
        #expect(try await files.search("porpoise").count == 1)
        files.clear()
        files.changed([other])
        await files.wait()
        #expect(files.status == .empty)
    }

    @Test("A subtree includes its root and nested files but never a sibling sharing its literal prefix")
    func subtree() async throws {
        let note = try store.write("Home/Documents/Inbox [x]_%/Sub/note.md", "goldfinch").standardizedFileURL
        _ = try store.write("Home/Documents/Inbox [x]_% extra/other.md", "warbler")
        let sub = note.deletingLastPathComponent()
        let inbox = sub.deletingLastPathComponent()
        let files = LocalFiles(directory: directory)
        #expect(files.start(FileSetup(home: home)))
        await files.wait()
        #expect(files.status == .ready(6))
        var paths: Set<String> = []
        try FileDatabase(directory: directory).read(.tree(inbox)) { item, _ in paths.insert(item.id) }
        #expect(paths == [inbox.path, sub.path, note.path])

        try FileManager.default.removeItem(at: sub)
        files.changed([sub, note])
        await files.wait()
        #expect(files.status == .ready(4))
        #expect(try await files.search("warbler").count == 1)
        var remaining: Set<String> = []
        try FileDatabase(directory: directory).read { item, _ in remaining.insert(item.id) }
        #expect(remaining.count == 4)
        #expect(!remaining.contains(sub.path) && !remaining.contains(note.path))
    }

    #if os(macOS)
        @Test("A real macOS directory change updates an approved index without a manual refresh")
        func liveEvents() async throws {
            _ = try store.write("Home/Documents/first.txt")
            let files = LocalFiles(directory: directory)
            files.startWatching()
            #expect(files.start(FileSetup(home: home)))
            await files.wait()
            try #require(files.monitoring)
            _ = try store.write("Home/Documents/added.md", "bluebird")
            while try await files.search("bluebird").isEmpty {
                // timing-ok: poll for an actual system event, bounded by the suite timeout.
                try await Task.sleep(for: .milliseconds(100))
            }
            files.togglePause()
            #expect(!files.monitoring)
            await files.wait()
            files.clear()
            await files.wait()
        }
    #endif
}
