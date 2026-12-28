import Foundation
import Testing

@testable import MorseDo

@Suite struct AppInventoryTests {
    private let store = TestFolder()

    /// Synthetic bundles in an isolated root. No installed software or user history is required.
    private func bundle(_ path: String, id: String, background: Bool = false) throws -> URL {
        let info: [String: Any] = [
            "CFBundleIdentifier": id, "CFBundlePackageType": "APPL", "CFBundleExecutable": "Example",
            "CFBundleDisplayName": "Mélodie", "LSApplicationCategoryType": "public.app-category.music",
            "CFBundleDocumentTypes": [["CFBundleTypeExtensions": ["midi"], "LSItemContentTypes": ["public.audio"]]],
            "LSBackgroundOnly": background,
        ]
        let file = try store.write(path + "/Contents/Info.plist")
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: file)
        _ = try store.executable(path + "/Contents/MacOS/Example", "")
        return store.url.appending(path: path, directoryHint: .isDirectory)
    }

    @Test(
        "A fresh search sees new and removed apps in subfolders but skips helpers, hidden folders and invalid bundles")
    func changes() throws {
        let roots = [store.url.appending(path: "Apps")]
        let first = try bundle("Apps/Studio Suite/Overtone.app", id: "org.test.over")
        _ = try bundle("Apps/Studio Suite/Overtone.app/Contents/Helpers/Agent.app", id: "org.test.agent")
        _ = try bundle("Apps/.private/Hidden.app", id: "org.test.hidden")
        _ = try bundle("Apps/Background.app", id: "org.test.headless", background: true)
        try store.write("Apps/Fake.app")
        let apps = AppInventory.scan(in: roots, running: [])
        #expect(apps.map(\.name) == ["Overtone"])
        let app = try #require(apps.first)
        #expect(app.matches("mélodie"))
        #expect(app.searchText.contains("music") && app.searchText.contains("midi") && app.searchText.contains("audio"))
        #expect(!app.searchText.contains(store.url.path))
        _ = try bundle("Apps/Second.app", id: "org.test.second")
        #expect(AppInventory.scan(in: roots, running: []).count == 2)
        try FileManager.default.removeItem(at: first)
        #expect(AppInventory.scan(in: roots, running: []).map(\.name) == ["Second"])
    }

    @Test("A running copy outside Applications wins over duplicate bundle IDs")
    func duplicates() throws {
        let roots = [store.url.appending(path: "Apps")]
        _ = try bundle("Apps/Editor.app", id: "org.test.editor")
        let other = try bundle("Elsewhere/Editor Beta.app", id: "org.test.editor")
        let apps = AppInventory.scan(in: roots, running: [other])
        #expect(apps.map(\.name) == ["Editor Beta"])
        #expect(apps.first?.running == true)
        let candidates = AppInventory.scan(in: roots, running: [other], includeMetadata: false, keepCopies: true)
        #expect(candidates.count == 2)
    }

    @Test("Any app can match from its own metadata, even beyond the first 21")
    func newApp() async throws {
        let known = (1...35).map {
            InstalledApp(url: URL(fileURLWithPath: "/Applications/Example \($0).app"), info: [:])
        }
        let app = InstalledApp(
            url: URL(fileURLWithPath: "/Applications/Folio.app"), info: [:],
            summary: "Organize the books in your library")
        let search = AppSearch(workspace: FakeWorkspace(apps: ["folio": app.url], inventory: known + [app])) {
            _, descriptions in
            #expect(descriptions.count == 36)
            return descriptions.map { $0.contains("books") ? 0.82 : 0.47 }
        }
        let command = try #require(QuickCommand.parse("open the app where I organize my books"))
        #expect(try await search.resolve(command) == .open(.app("Folio")))
    }

    @Test("Running and recent apps sort close choices without silently resolving a tie")
    func preference() async throws {
        let apps = ["Old", "Recent", "Running"].enumerated().map { i, name in
            InstalledApp(
                url: URL(fileURLWithPath: "/Applications/\(name).app"), info: [:],
                running: i == 2, lastUsed: Date(timeIntervalSince1970: i == 1 ? 200 : 100))
        }
        let search = AppSearch(workspace: FakeWorkspace(inventory: apps)) { _, _ in [0.82, 0.81, 0.8] }
        let command = try #require(QuickCommand.parse("open my music player"))
        #expect(try await search.resolve(command) == .ask(["Running", "Recent", "Old"]))
    }

    @Test("A shared display name asks, but an exact filename wins without embedding")
    func aliases() async throws {
        let apps = ["Chorus", "Cadence"].map {
            InstalledApp(url: URL(fileURLWithPath: "/Applications/\($0).app"), info: ["CFBundleName": "Music Player"])
        }
        let command = try #require(QuickCommand.parse("open Music Player"))
        let unexpected: AppSearch.Scores = { _, _ in
            Issue.record("An exact name should bypass the model")
            return []
        }
        let ambiguous = AppSearch(workspace: FakeWorkspace(inventory: apps), scores: unexpected)
        #expect(try await ambiguous.resolve(command) == .ask(["Chorus", "Cadence"]))

        let path = "/Applications/Music Player.app"
        let exact = InstalledApp(url: URL(fileURLWithPath: path, isDirectory: true), info: [:])
        let workspace = FakeWorkspace(
            apps: ["music player": URL(fileURLWithPath: path, isDirectory: false)], inventory: apps + [exact])
        for search in [AppSearch(workspace: workspace), AppSearch(workspace: workspace, scores: unexpected)] {
            #expect(try await search.resolve(command) == .open(.app("Music Player")))
        }
    }

    @Test("An app disappearing during scoring is not launched or silently replaced")
    func disappeared() async throws {
        let app = InstalledApp(url: URL(fileURLWithPath: "/Applications/Example.app"), info: [:])
        let search = AppSearch(workspace: FakeWorkspace(inventory: [app])) { _, _ in [0.92] }
        let command = try #require(QuickCommand.parse("open the app for drawing"))
        #expect(try await search.resolve(command) == .ask([]))
    }
}
