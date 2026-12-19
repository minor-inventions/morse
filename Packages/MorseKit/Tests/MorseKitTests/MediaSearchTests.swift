import Foundation
import Testing

@testable import MorseSearch

#if os(macOS)
    import AVFoundation
#endif

@MainActor @Suite struct MediaSearchTests {
    @Test("Local recordings stay local without taking web searches, apps or multi-step requests")
    func routes() {
        for query in [
            "Find the video of my dog jumping into the pool", "Find the meeting where we discussed pricing",
            "Show me the screen recording where I encountered that error",
            "Find the podcast where they talked about sleep",
            "Find my voice memo from yesterday", "Show me clips of the ocean",
        ] { #expect(FileRequest.parse(query) != nil, "\(query)") }
        for query in [
            "open Apple Podcasts", "open Voice Memos", "open the video editor", "find videos on YouTube",
            "find the video and share it", "find the clip then delete it", "find a video online",
            "find my meeting in Calendar",
        ] { #expect(FileRequest.parse(query) == nil, "\(query)") }
    }

    @Test("Moment ranking keeps the best timestamp, respects filename priority and expires on edits or model changes")
    func ranking() throws {
        let store = TestFolder()
        let url = try store.write("Docs/Beach.mp4").standardizedFileURL
        let scope = FileScope(folders: [url.deletingLastPathComponent()])
        let db = try FileDatabase(directory: store.url.appending(path: "Index"))
        let movie = FileTree.item(url, try #require(FileTree.attributes(url)))
        try db.save(movie, body: "")
        var vector = [Float](repeating: 0, count: 768)
        vector[4] = 1
        for (track, second, score) in [
            (MediaMoment.Track.frame, 0, Float(0.68)), (.frame, 6, 0.72), (.sound, 25, 0.83),
        ] {
            try db.saveMoment(MediaMoment(track: track, seconds: second), vector: vector.map { $0 * score }, for: movie)
        }
        try db.finishMedia(movie)
        let results = try db.matches(FileQuery("video of a canoe"), vector: vector, scope: scope, photos: nil)
        #expect(results.count == 1)
        #expect(results.first?.moment == MediaMoment(track: .sound, seconds: 25))
        #expect(results.first?.moment?.time == "0:25")
        #expect(
            try db.matches(FileQuery("beach"), vector: vector, scope: scope, photos: nil).first?.moment?.seconds == 25)
        #expect(try db.matches(FileQuery("photo of a canoe"), vector: vector, scope: scope, photos: nil).isEmpty)
        #expect(try db.matches(FileQuery("video of a canoe"), vector: vector, scope: FileScope(), photos: nil).isEmpty)
        #expect(try db.lastSecond(.frame, for: movie) == 6)
        try db.resetVectors(to: "next")
        #expect(try db.lastSecond(.sound, for: movie) == nil)
        try db.read { _, done in #expect(!done) }
        try db.saveMoment(MediaMoment(track: .frame, seconds: 3), vector: vector, for: movie)
        try db.save(movie, body: "")
        #expect(try db.lastSecond(.frame, for: movie) == nil)
        #expect(MediaMoment(track: .sound, seconds: 3_665).time == "1:01:05")
    }

    @Test("Filenames and dates work before the model download")
    func names() async throws {
        let store = TestFolder()
        for name in ["Zoo.MOV", "Zoo.m4a", "Zoo.mp3", "Zoo.jpg", "Zoo.txt"] {
            _ = try store.write("Docs/" + name)
        }
        let files = LocalFiles(directory: store.url.appending(path: "index"))
        files.add(store.url.appending(path: "Docs"))
        await files.wait()
        #expect(try await files.search("zoo videos today").count == 1)
        #expect(try await files.search("voice memo zoo").count == 2)
        #expect(try await files.search("zoo recordings").count == 3)
        #expect(try await files.search("zoo audio yesterday").isEmpty)
        #expect(FileQuery("the meeting where we discussed pricing").terms == ["pricing"])
        #expect(FileQuery("the podcast where they talked about sleep").terms == ["sleep"])
        #expect(FileQuery("screen recording showing error").terms == ["error"])
        #expect(FileQuery("the screenshot showing a screen recording").kind == "screenshot")
        #expect(FileQuery("the video about a voice memo").kind == "video")
    }

    #if os(macOS)
        @Test("Repeated shots are skipped, audio windows overlap and a player seeks without playing")
        func playback() async throws {
            let store = TestFolder()
            let directory = store.url.appending(path: "index")
            let docs = store.url.appending(path: "Docs").standardizedFileURL
            try await MediaFixture.movie(docs.appending(path: "a.mov"))
            try MediaFixture.recording(docs.appending(path: "b.wav"))
            let count = MediaFixture.Counter()
            let files = LocalFiles(directory: directory)
            files.useEncoder(MediaFixture.encoder(count))
            files.add(docs)
            await files.wait()
            let clip = try #require(try await files.search("video of a square").first)
            #expect(clip.moment == MediaMoment(track: .frame, seconds: 6))
            let audio = try #require(try await files.search("audio of a tone").first)
            #expect(audio.moment == MediaMoment(track: .sound, seconds: 25))
            for item in [clip, audio] {
                let player = try #require(await files.player(for: item))
                #expect(player.rate == 0)
                let seconds = try #require(item.moment?.seconds)
                #expect(abs(player.currentTime().seconds - Double(seconds)) < 0.1)
            }
            files.refresh()
            await files.wait()
            #expect(count.frames.withLock { $0 } == 2)
            files.clear()
            await files.wait()
            #expect(await files.player(for: clip) == nil)
        }
    #endif
}
