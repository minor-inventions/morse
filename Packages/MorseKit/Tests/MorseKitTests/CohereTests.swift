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
        #expect(FakeEngine(name: "Parakeet").style.rules.isEmpty)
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

    @Test("Only missing or wrong files are fetched again, and files Morse doesn't know are deleted")
    func wanted() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cohere-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let good = Data("good".utf8)
        let pinned = PinnedModel(
            repo: "r", revision: String(repeating: "a", count: 40), folder: "f",
            files: [
                "a.json": .init(good.count, PinnedModel.sha256(of: try write(good, "a.json", in: folder))!),
                "b.json": .init(4, String(repeating: "0", count: 64)),
                "c.json": .init(9, String(repeating: "0", count: 64)),
            ])
        _ = try write(Data("bad!".utf8), "b.json", in: folder)
        _ = try write(Data("x".utf8), "stray.bin", in: folder)

        #expect(CohereSpeech.wanted(pinned, in: folder) == ["b.json", "c.json"])
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "stray.bin").path))
        #expect(CohereSpeech.wanted(pinned, in: folder.appending(path: "nowhere")) == ["a.json", "b.json", "c.json"])
    }

    private func write(_ data: Data, _ name: String, in folder: URL) throws -> URL {
        let url = folder.appending(path: name)
        try data.write(to: url)
        return url
    }
}
