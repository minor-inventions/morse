import Foundation
import Testing

@testable import MorseSpeech

/// Speech models come from a fixed commit and are checked against hashes Morse ships.
@Suite("Pinned speech models")
struct PinnedModelTests {
    private let scratch = TestFolder()

    /// A pinned model of two files and their known SHA-256 digests.
    private func setUp() throws -> (PinnedModel, URL) {
        let file = "Encoder.mlmodelc/weights/weight.bin"
        try scratch.write(file, "weights")
        try scratch.write("vocab.json", "{}")
        let pinned = PinnedModel(
            repo: "FluidInference/test-coreml", revision: String(repeating: "a", count: 40), folder: "test",
            files: [
                file: .init(7, "9a129038d9a00aed0cf6a7ea059ca50a813449061ab87848cf1a13eafdf33b2c"),
                "vocab.json": .init(2, "44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a"),
            ])
        return (pinned, scratch.url)
    }

    @Test("Files that match are loaded; the revision marker and half-downloaded files don't count")
    func matches() throws {
        let (pinned, folder) = try setUp()
        try Data("x\n".utf8).write(to: folder.appendingPathComponent(".fluidaudio-revision"))
        try Data("junk".utf8).write(to: folder.appendingPathComponent("vocab.json.partial"))
        #expect(pinned.mismatches(in: folder).isEmpty)
        try pinned.verify(folder, model: "Test")
    }

    @Test("A reload trusts untouched files; one rewritten with its old size and date put back is hashed again")
    func stamps() throws {
        let (_, folder) = try setUp()
        let path = "Encoder.mlmodelc/weights/weight.bin"
        let weights = folder.appendingPathComponent(path).path
        var original = stat()
        #expect(lstat(weights, &original) == 0)
        let first = FileStamp.files(in: folder)
        #expect(Set(first.keys) == [path, "vocab.json"])
        #expect(FileStamp.files(in: folder) == first)
        // Same size, then the exact old dates back (to the nanosecond): only the change time moves.
        let handle = try #require(FileHandle(forWritingAtPath: weights))
        try handle.write(contentsOf: Data("weightz".utf8))
        try handle.close()
        let times = [original.st_atimespec, original.st_mtimespec]
        #expect(utimensat(AT_FDCWD, weights, times, 0) == 0)
        let rewritten = try #require(FileStamp.files(in: folder)[path])
        let before = try #require(first[path])
        #expect(
            rewritten.size == before.size && rewritten.modified == before.modified && rewritten.inode == before.inode)
        #expect(rewritten.changed != before.changed)
        #expect(FileStamp.files(in: folder.appendingPathComponent("missing")).isEmpty)
    }

    @Test("A changed file, a file of the wrong size, an unknown file or a link doesn't match")
    func mismatches() throws {
        let (pinned, folder) = try setUp()
        try Data("weightz".utf8).write(to: folder.appendingPathComponent("Encoder.mlmodelc/weights/weight.bin"))
        try Data("{ }".utf8).write(to: folder.appendingPathComponent("vocab.json"))
        try Data("extra".utf8).write(to: folder.appendingPathComponent("Extra.mlmodelc"))
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("link.json"),
            withDestinationURL: folder.appendingPathComponent("vocab.json"))
        #expect(
            pinned.mismatches(in: folder) == [
                "Encoder.mlmodelc/weights/weight.bin", "Extra.mlmodelc", "link.json", "vocab.json",
            ])
    }

    @Test("A download that doesn't match is refused, says so plainly, and is deleted to try again")
    func verifyFails() throws {
        let (pinned, folder) = try setUp()
        try Data("evil".utf8).write(to: folder.appendingPathComponent("vocab.json"))
        #expect(throws: ModelDidntMatch(model: "Parakeet Clean", files: ["vocab.json"])) {
            try pinned.verify(folder, model: "Parakeet Clean")
        }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(
            ModelDidntMatch(model: "Parakeet Clean", files: []).localizedDescription
                == "The Parakeet Clean download didn't match the copy Morse expects, so it wasn't used.")
    }

    @Test("An empty or missing folder never passes")
    func emptyFolder() throws {
        let (pinned, folder) = try setUp()
        try FileManager.default.removeItem(at: folder)
        #expect(pinned.mismatches(in: folder) == ["(no files)"])
    }

    @Test("A model downloaded before pinning is kept, offline, only when every file matches")
    func adopt() throws {
        let (pinned, folder) = try setUp()
        let marker = folder.appendingPathComponent(".fluidaudio-revision")
        #expect(pinned.adopt(folder))
        #expect(try String(contentsOf: marker, encoding: .utf8) == pinned.revision + "\n")

        // A marker already there is FluidAudio's to judge: never rewritten.
        try Data("other\n".utf8).write(to: marker)
        #expect(!pinned.adopt(folder))
        #expect(try String(contentsOf: marker, encoding: .utf8) == "other\n")

        // Files that don't match: no marker, so FluidAudio fetches the pinned commit.
        try FileManager.default.removeItem(at: marker)
        try Data("changed".utf8).write(to: folder.appendingPathComponent("vocab.json"))
        #expect(!pinned.adopt(folder))
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    @Test(
        "Every FluidAudio model: the Parakeet choices, the word checker and the voice, pinned to the repo and folder FluidAudio uses"
    )
    func everyChoicePinned() throws {
        // Parakeet Ultra and Multilingual share one download.
        var pinnings = try SpeechModel.all.filter { $0.engine == .parakeet && $0 != .ultra }.map {
            try #require(ParakeetSpeech.pinning($0))
        }
        pinnings.append(ParakeetSpeech.wordCheckerPinning)
        // Kokoro: its Core ML chain and its pronunciation files, from one repo.
        for (pinned, folder) in KokoroVoice.pins {
            pinnings.append(
                (pinned, "FluidInference/kokoro-82m-coreml", String(folder.path.split(separator: "Models/").last!)))
        }
        for (pinned, repo, folder) in pinnings {
            #expect(pinned.repo == repo)
            #expect(pinned.folder == folder)
            #expect(pinned.revision.count == 40 && pinned.revision.allSatisfy(\.isHexDigit))
            #expect(!pinned.files.isEmpty)
            for file in pinned.files.values {
                #expect(file.sha256.count == 64 && file.sha256.allSatisfy(\.isHexDigit))
                #expect(file.size > 0)
            }
        }
        #expect(Set(pinnings.map(\.pinned.folder)).count == pinnings.count)
        #expect(PinnedModel.all.count == pinnings.count)
    }

    @Test("Downloads go to Hugging Face itself, at the pinned commits, never main")
    func registry() {
        ParakeetSpeech.pinDownloads()
        let registry = ParakeetSpeech.registry
        #expect(registry.base == "https://huggingface.co")
        #expect(registry.revisions == PinnedModel.revisions)
        #expect(!registry.revisions.values.contains("main"))
        #expect(Set(registry.revisions.keys) == Set(PinnedModel.all.map(\.repo)))
    }
}

/// `MORSE_CHECK_MODELS=1 just test --filter InstalledModels`: the models already on this
/// Mac, downloaded by FluidAudio, against the pins. Off by default: a Mac that downloaded
/// before a pin moved holds older files, which Morse replaces on the next load.
@Suite("Installed models", .enabled(if: ProcessInfo.processInfo.environment["MORSE_CHECK_MODELS"] == "1"))
struct InstalledModelsTests {
    @Test("Every model in FluidAudio's cache matches its pin", arguments: PinnedModel.all)
    func installed(pinned: PinnedModel) throws {
        let folder = URL.applicationSupportDirectory.appendingPathComponent("FluidAudio/Models/\(pinned.folder)")
        try #require(FileManager.default.fileExists(atPath: folder.path), "\(pinned.folder) isn't downloaded")
        let started = ContinuousClock.now
        #expect(pinned.mismatches(in: folder) == [])
        print("\(pinned.folder): \(pinned.files.count) files checked in \(started.duration(to: .now))")
    }
}

/// `MORSE_LIVE_MODELS=1 just test --filter PinnedDownload`: real downloads from Hugging
/// Face at the pinned commits (about 100 MB, and 570 MB for Cohere Nano), checked against
/// the hashes Morse ships.
@Suite("Pinned download", .enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_MODELS"] == "1"))
struct PinnedDownloadTests {
    private let scratch = TestFolder()

    @Test("The word checker downloads from its pinned commit and matches every hash")
    func wordChecker() async throws {
        let parent = scratch.url
        let wrong = try await ParakeetSpeech.downloadWordChecker(into: parent)
        #expect(wrong == [])
        let marker = parent.appendingPathComponent("parakeet-ctc-110m-coreml/.fluidaudio-revision")
        #expect(try String(contentsOf: marker, encoding: .utf8) == PinnedModel.wordChecker.revision + "\n")
    }

    @Test("Cohere Nano downloads through Morse's own path, from its pinned commit, and loads")
    func cohereNano() async throws {
        let store = scratch.url
        let steps = Steps()
        let speech = try await CohereSpeech.load(store: store) { step in Task { await steps.add(step) } }
        let folder = store.appendingPathComponent(PinnedModel.cohereNano.folder)
        #expect(PinnedModel.cohereNano.mismatches(in: folder) == [])
        #expect(Set(PinnedModel.modelFiles(in: folder)) == Set(PinnedModel.cohereNano.files.keys))
        #expect(speech.name == "Cohere Nano")
        let seen = await steps.all
        #expect(seen.contains { $0.downloading } && seen.contains { $0.fraction == 1 })
    }
}

private actor Steps {
    var all: [LoadStep] = []
    func add(_ step: LoadStep) { all.append(step) }
}
