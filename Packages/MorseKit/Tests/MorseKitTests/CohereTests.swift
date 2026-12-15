import Foundation
import MorseCore
import MorsePipeline
import Testing

@testable import MorseModels
@testable import MorseSpeech

@Suite struct CohereStyleTests {
    private func styled(_ text: String) -> String {
        TextRules.cohere.apply(text, in: .prose).text
    }

    @Test(
        "Cohere's numbers are written the way they were said, as Parakeet writes them",
        arguments: [
            ("Add a dash of salt and stir it for 2 minutes.", "Add a dash of salt and stir it for two minutes."),
            ("We waited in line for 20 minutes at the bakery.", "We waited in line for twenty minutes at the bakery."),
            ("The ship left port at 8 in the morning.", "The ship left port at eight in the morning."),
            ("There were 500 errors in the report.", "There were five hundred errors in the report."),
            ("It's -2 degrees outside, so bring a coat.", "It's minus two degrees outside, so bring a coat."),
            ("Call me at 4.05 if the meeting runs late.", "Call me at four oh five if the meeting runs late."),
            ("Meet me by 10:30.", "Meet me by ten thirty."),
            ("See you at 7:00.", "See you at seven o'clock."),
            ("The total is $420.", "The total is four hundred and twenty dollars."),
            ("Revenue grew 8%, mostly from the new plan.", "Revenue grew eight percent, mostly from the new plan."),
            ("Line 42 has the bug.", "Line forty two has the bug."),
            ("Return a 404.", "Return a four oh four."),
            ("He scored 15 points.", "He scored fifteen points."),
        ])
    func numbers(cohere: String, said: String) {
        #expect(styled(cohere) == said)
    }

    @Test(
        "Code, decimals, years and big numbers stay as written",
        arguments: [
            "Set the className to flex and gap-4.", "Run python3 on it.", "Bump it to v2.", "Close #12 today.",
            "Pi is 3.14 or so.", "It shipped in 2026.", "Kill the dev server on localhost:3000.",
            "Open localhost 5173.", "Use head -5 on the log.", "Version 2.0 is out.", "It's 007's car.",
            "Read 1,000 lines.", "Set it to 0.5.", "Call 555-1234.", "Use the 3rd one.", "Check test_2.py.",
        ])
    func leavesCodeAlone(text: String) {
        #expect(styled(text) == text)
    }

    @Test("Parakeet has no style rules: what it writes goes to the other stages as it is")
    func parakeetHasNone() {
        #expect(FixedSpeech(name: "Parakeet", text: "").style.rules.isEmpty)
        #expect(!TextRules.cohere.rules.isEmpty)
    }
}

/// Writes like Cohere: digits, and the style rules that come with it.
private struct CohereLike: SpeechToText {
    let reply: String
    let name = "Cohere-like"
    var style: TextRules { .cohere }
    func transcribe(_ samples: [Float]) async throws -> String { reply }
}

@Suite struct CohereThroughThePipelineTests {
    let loud = [Float](repeating: 0.2, count: Audio.sampleRate)

    private func pasted(_ reply: String, in place: Place) async throws -> String {
        let pipeline = Pipeline(speech: CohereLike(reply: reply), starter: .starter)
        let dictation = try await pipeline.run(loud, context: Context(place: place), mode: .dictate)
        guard case .paste(let text) = dictation.outcome else { return "" }
        return text
    }

    @Test(
        "In code places Morse's rules turn the said numbers back into code",
        arguments: [
            ("Return a 404 and set the header.", "Return a 404 and set the header."),
            ("Kill the dev server on localhost 3000.", "Kill the dev server on localhost:3000."),
            ("Open localhost colon 5173.", "Open localhost:5173."),
            ("Go to line 42.", "Go to line 42."),
            ("Swift 6 strict concurrency says no.", "Swift 6 strict concurrency says no."),
            ("Set the content-type header to JSON.", "Set the Content-Type header to JSON."),
            ("Then run docker compose up-d.", "Then run docker compose up -d."),
            ("Run PyTest on it.", "Run pytest on it."),
            ("Open it with GHPR create.", "Open it with gh pr create."),
        ])
    func codePlaces(cohere: String, pasted expected: String) async throws {
        #expect(try await pasted(cohere, in: .terminal) == expected)
    }

    @Test("In prose the numbers stay as said, and hyphens are English")
    func prose() async throws {
        #expect(try await pasted("Back in 5 minutes.", in: .prose) == "Back in five minutes.")
        #expect(
            try await pasted("Go with plan-B and a well-known name.", in: .terminal)
                == "Go with plan-B and a well-known name.")
        #expect(try await pasted("I can attest to that.", in: .terminal) == "I can attest to that.")
    }
}

@Suite struct CohereDownloadTests {
    @Test("Nano is pinned to one commit of the MLX build, five files, each with a size and SHA-256")
    func pinned() {
        let pinned = PinnedModel.cohereNano
        #expect(pinned.repo == "mlx-community/cohere-transcribe-2.0-nano-8bit")
        #expect(pinned.revision.count == 40 && pinned.revision.allSatisfy(\.isHexDigit))
        #expect(
            Set(pinned.files.keys) == [
                "config.json", "model.safetensors", "processor_config.json", "tokenizer.json", "tokenizer_config.json",
            ])
        for file in pinned.files.values {
            #expect(file.size > 0 && file.sha256.count == 64 && file.sha256.allSatisfy(\.isHexDigit))
        }
        #expect(PinnedModel.own == [.cohereNano])
        // FluidAudio's overrides never name a repo it doesn't download.
        #expect(PinnedModel.revisions[pinned.repo] == nil)
    }

    @Test("Each file comes from huggingface.co at the pinned commit, never main")
    func addresses() {
        let download = ModelDownload(
            repo: "mlx-community/m", revision: "abc123", files: [.init(path: "config.json", size: 10)])
        #expect(
            download.url(of: download.files[0]).absoluteString
                == "https://huggingface.co/mlx-community/m/resolve/abc123/config.json")
    }

    @Test("Redirects are followed only to Hugging Face's own hosts, over https")
    func redirects() {
        #expect(ModelDownload.follows(URL(string: "https://huggingface.co/api/resolve-cache/x")))
        #expect(ModelDownload.follows(URL(string: "https://us.aws.cdn.hf.co/xet-bridge-us/abc")))
        #expect(ModelDownload.follows(URL(string: "https://cdn-lfs.huggingface.co/abc")))
        #expect(!ModelDownload.follows(URL(string: "http://us.aws.cdn.hf.co/abc")))
        #expect(!ModelDownload.follows(URL(string: "https://evilhf.co/abc")))
        #expect(!ModelDownload.follows(URL(string: "https://huggingface.co.example.com/abc")))
        #expect(!ModelDownload.follows(nil))
    }

    @Test("A valid cache hashes each pinned file once and downloads nothing", arguments: [false, true])
    func validCache(hasExtra: Bool) async throws {
        let (pinned, folder) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        if hasExtra {
            try Data("x".utf8).write(to: folder.appending(path: "stray.bin"))
        }
        var digests: [String: Int] = [:]
        try await CohereSpeech.prepare(
            pinned, in: folder, model: "Test",
            digest: { url in
                digests[url.lastPathComponent, default: 0] += 1
                return PinnedModel.sha256(of: url)
            }
        ) { _ in
            Issue.record("A valid cache should not download")
        }
        #expect(digests == ["a.json": 1, "b.json": 1, "c.json": 1])
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "stray.bin").path))
    }

    @Test("Repair fetches the needed pins, or every pin for a new cache", arguments: [false, true])
    func repair(empty: Bool) async throws {
        let (pinned, folder) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        if empty {
            try FileManager.default.removeItem(at: folder)
        } else {
            try Data("bad!".utf8).write(to: folder.appending(path: "b.json"))
            let missing = folder.appending(path: "c.json")
            try FileManager.default.removeItem(at: missing)
            try FileManager.default.createDirectory(at: missing, withIntermediateDirectories: false)
        }

        var requests: [[String]] = []
        try await CohereSpeech.prepare(pinned, in: folder, model: "Test") { download in
            requests.append(download.files.map(\.path))
            #expect(download.repo == pinned.repo)
            #expect(download.revision == pinned.revision)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in download.files {
                #expect(file.size == good.count)
                let target = folder.appending(path: file.path)
                try? FileManager.default.removeItem(at: target)
                try good.write(to: target)
            }
        }
        #expect(requests == (empty ? [["a.json", "b.json", "c.json"]] : [["b.json", "c.json"]]))
        #expect(pinned.mismatches(in: folder).isEmpty)
    }

    @Test(
        "A repair can't proceed with missing or damaged pins, including files that were not downloaded",
        arguments: [("b.json", false), ("b.json", true), ("a.json", true)])
    func invalidRepair(path: String, corrupt: Bool) async throws {
        let (pinned, folder) = try fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let needed = folder.appending(path: "b.json")
        try FileManager.default.removeItem(at: needed)

        await #expect(throws: ModelDidntMatch(model: "Test", files: [path])) {
            try await CohereSpeech.prepare(pinned, in: folder, model: "Test") { download in
                #expect(download.files.map(\.path) == ["b.json"])
                if corrupt {
                    try good.write(to: needed)
                    try Data("bad!".utf8).write(to: folder.appending(path: path))
                }
            }
        }
        #expect(FileManager.default.fileExists(atPath: folder.path) == !corrupt)
    }

    private let good = Data("good".utf8)

    private func fixture() throws -> (PinnedModel, URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cohere-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pin = PinnedModel.File(good.count, "770e607624d689265ca6c44884d0807d9b054d23c473c106c72be9de08b7376c")
        let pinned = PinnedModel(
            repo: "r", revision: String(repeating: "a", count: 40), folder: "f",
            files: ["a.json": pin, "b.json": pin, "c.json": pin])
        for path in pinned.files.keys {
            try good.write(to: folder.appending(path: path))
        }
        return (pinned, folder)
    }
}
