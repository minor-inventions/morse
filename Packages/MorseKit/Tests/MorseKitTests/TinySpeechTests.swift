import Foundation
import Testing

@testable import MorseSpeech

@Suite struct TinySpeechTests {
    @Test func optionalEnglishPack() {
        #expect(SpeechModel.standard == .cohereNano)
        #expect(SpeechModel(id: "tinyasr") == .tinyASR)
        #expect(!ParakeetSpeech.supports(.tinyASR))
        let asset = LocalAsset.speech(.tinyASR)
        #expect(asset.bytes == 34_138_702)
        #expect(asset.pins.map(\.0) == [.tinyASR])
        #expect(asset.source?.lastPathComponent == PinnedModel.tinyASR.revision)
        #expect(
            !LocalModelUse(chosen: .cohereNano, active: .cohereNano, loading: nil, cleanup: .localCleanup(.apple))
                .protected.contains(asset))
    }

    @Test func wordsJoinAcrossPieces() throws {
        var text = ""
        try TinySpeech.append(Data(#"[{"text":"First"}]"#.utf8), to: &text)
        try TinySpeech.append(Data(#"[{"text":",","join":true},{"text":"second."}]"#.utf8), to: &text)
        #expect(text == "First, second.")
        #expect(throws: TinySpeech.Failure.decode) {
            try TinySpeech.append(Data("invalid".utf8), to: &text)
        }
    }

    @Test func corruptCompression() throws {
        let scratch = TestFolder()
        let file = try scratch.write("bad.gz")
        try Data([0, 1, 2]).write(to: file)
        #expect(throws: TinySpeech.Failure.load) { try TinySpeech.unpack(file, size: 4) }
    }
}
