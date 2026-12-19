import Foundation
import Testing

@testable import MorseDo
@testable import MorseSearch
@testable import MorseSpeech

@Suite struct AppEmbeddingsTests {
    @Test("One verified model supports text, image and audio search")
    func asset() {
        #expect(LocalAsset.all.contains(.appSearch))
        #expect(LocalAsset.appSearch.bytes == 839_171_211)
        #expect(PinnedModel.embeddingGemma.repo == "minor-inventions/embeddinggemma-2-mlx-8bit")
        #expect(PinnedModel.embeddingGemma.files.count == 6)
    }

    @Test("Searching without a download stays offline")
    func absent() async throws {
        let store = TestFolder()
        let model = AppEmbeddings(store: store.url)
        await #expect(throws: (any Error).self) {
            try await model.scores("open my database manager", descriptions: ["TablePlus"])
        }
        #expect(
            !FileManager.default.fileExists(atPath: store.url.appending(path: PinnedModel.embeddingGemma.folder).path))
    }

    @Test(
        "Real MLX app, document, image, video and audio search",
        .enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_EMBEDDINGS"] == "1"))
    func live() async throws {
        let store = TestFolder()
        try await AppEmbeddings.download(store: store.url) { _ in }
        let model = AppEmbeddings(store: store.url)
        let names = [
            "TablePlus", "Keynote", "Preview", "Terminal", "ChatGPT", "Slack", "Mail", "Pages",
            "Photos", "Safari", "Sketchbook", "Cadence",
        ]
        let apps = names.map { name in
            InstalledApp(
                url: URL(fileURLWithPath: "/Applications/" + name + ".app"), info: [:],
                summary: name == "Cadence" ? "Music player for listening to songs and playlists" : nil)
        }
        let workspace = FakeWorkspace(
            apps: Dictionary(uniqueKeysWithValues: apps.map { ($0.name.lowercased(), $0.url) }), inventory: apps)
        let descriptions = apps.map(\.searchText)
        let index = await AppIndex { progress in
            try await model.prepare(descriptions: descriptions, progress: progress)
        }
        await index.installed(true)
        try await index.waitUntilReady()
        try await model.prepare(descriptions: descriptions) { _ in
            Issue.record("Unchanged descriptions should reuse the background index")
        }
        let fixture = TestFolder()
        _ = try fixture.write("docs/Travel.txt", "A plane ticket for a long international flight")
        _ = try fixture.write("docs/Lease.md", "Rental agreement between the landlord and tenant for an apartment")
        try ImageFixture.circle.write("docs/001.png", in: fixture)
        try ImageFixture.square.write("docs/002.png", in: fixture)
        try await MediaFixture.movie(fixture.url.appending(path: "docs/003.mov"))
        try MediaFixture.recording(fixture.url.appending(path: "docs/004.wav"))
        let files = await LocalFiles(directory: fixture.url.appending(path: "index"))
        await files.useEncoder(
            FileEncoder(
                revision: AppEmbeddings.revision,
                documents: { try await model.documentVectors($0) }, query: { try await model.queryVector($0) },
                image: { try await model.imageVector($0.pixels) }, audio: { try await model.audioVector($0) }))
        await files.add(fixture.url.appending(path: "docs"))
        await files.wait()
        let matches = try await files.search("housing contract")
        #expect(matches.first?.url.lastPathComponent == "Lease.md")
        for (query, name) in [("photo of a red circle", "001.png"), ("image of a blue square", "002.png")] {
            let results = try await files.search(query)
            #expect(results.first?.url.lastPathComponent == name, "\(query)")
        }
        let movie = try #require(try await files.search("video of a blue square").first)
        #expect(movie.moment == MediaMoment(track: .frame, seconds: 6))
        let db = try FileDatabase(directory: fixture.url.appending(path: "index"))
        let recording = try #require(try await files.search("004 wav", byMeaning: false).first)
        #expect(try db.lastSecond(.sound, for: recording) == 25)
        let search = AppSearch(workspace: workspace) { query, descriptions in
            try await model.scores(query, descriptions: descriptions)
        }
        for (query, expected) in [
            ("launch my database manager", "TablePlus"),
            ("open the app for making slide decks", "Keynote"),
            ("open the tool for annotating PDFs", "Preview"),
            ("open my music player", "Cadence"),
        ] {
            let command = try #require(QuickCommand.parse(query))
            let match = try await search.resolve(command)
            #expect(match == .open(.app(expected)), "\(query)")
        }
    }
}
