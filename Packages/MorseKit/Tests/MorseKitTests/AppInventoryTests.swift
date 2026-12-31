import Foundation
import Testing

@testable import MorseSearch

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
        #expect(AppSearch.named("mélodie", in: apps) == [app])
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
    }
}
