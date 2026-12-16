import Foundation
import Testing

@testable import MorseSpeech

@Suite struct TextWeightsTests {
    @Test("Cleanup candidates are eval-only, each in its own folder, with only the files a text model loads")
    func candidates() {
        let all = [TextWeights.qwen3] + TextWeights.candidates
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(Set(all.map(\.pinned.folder)).count == all.count)
        for weights in TextWeights.candidates {
            // The app downloads only its own models; a candidate never joins them.
            #expect(!PinnedModel.own.contains(weights.pinned))
            #expect(!weights.closesThinking)
            #expect(weights.pinned.revision.count == 40)
            #expect(weights.pinned.files["model.safetensors"] != nil)
            #expect(weights.pinned.files["chat_template.jinja"] != nil)
            for file in weights.pinned.files.values {
                #expect(file.size > 0 && file.sha256.count == 64 && file.sha256.allSatisfy(\.isHexDigit))
            }
        }
        #expect(TextWeights.qwen3.pinned == .qwen && TextWeights.qwen3.closesThinking)
    }
}
