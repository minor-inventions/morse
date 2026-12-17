import MorseModels

/// Pinned weights `DownloadedText` can run. The app downloads only Gemma 4 E2B, and runs
/// Qwen3 1.7B only until E2B replaces it. The candidates are for
/// `just eval --local-cleanup <id>` to compare against it, and nothing in the app offers or
/// fetches them (docs/research/cleanup-models.md).
public struct TextWeights: Sendable, Equatable {
    /// What `just eval --local-cleanup` takes.
    public let id: String
    public let name: String
    let pinned: PinnedModel
    /// Qwen3's pinned tokenizer predates its `enable_thinking` switch, so Morse closes the
    /// empty reasoning block itself. Qwen3.5's template already does; Gemma 4 thinks only
    /// when asked.
    let closesThinking: Bool

    public var gigabytes: Double { Double(pinned.files.values.map(\.size).reduce(0, +)) / 1e9 }

    public static let qwen3 = TextWeights(
        id: "qwen", name: "Qwen3 1.7B", pinned: .qwen, closesThinking: true)
    public static let qwen35 = TextWeights(
        id: "qwen3.5-2b", name: "Qwen3.5 2B", pinned: .qwen35, closesThinking: false)
    public static let gemma4 = TextWeights(
        id: "gemma4-e4b", name: "Gemma 4 E4B", pinned: .gemma4, closesThinking: false)
    public static let gemma4Small = TextWeights(
        id: "gemma4-e2b", name: LocalTextModel.downloaded.name, pinned: .gemma4Small, closesThinking: false)

    /// What the app downloads.
    public static let standard = gemma4Small
    public static let candidates: [TextWeights] = [.qwen35, .gemma4]
}

extension PinnedModel {
    /// Text weights only: the vision and audio parts of these checkpoints are in the
    /// safetensors, and MLX's text loaders drop them. Pinned by hand from the Hugging Face
    /// tree at each commit (LFS SHA-256s; the small files hashed after download).
    static let qwen35 = PinnedModel(
        repo: "mlx-community/Qwen3.5-2B-4bit", revision: "674aaa7240b91e8012fcad5d791b7dfe5ba90207",
        folder: "Qwen3.5-2B-4bit",
        files: [
            "chat_template.jinja": .init(7755, "273d8e0e683b885071fb17e08d71e5f2a5ddfb5309756181681de4f5a1822d80"),
            "config.json": .init(3113, "beb7fc5a6e0405fe332821cf1a8ef7b69bb390a8c8933171647de5579debf949"),
            "model.safetensors": .init(
                1_722_271_785, "713fe7e5d3c3965f7106b0d0ee17615f7869c23c8d327996df8c1196fbcf07d5"),
            "tokenizer.json": .init(19_989_343, "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"),
            "tokenizer_config.json": .init(1139, "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182"),
        ])

    static let gemma4 = PinnedModel(
        repo: "mlx-community/gemma-4-e4b-it-4bit", revision: "475b9088d29754a3379866cf5aeb6b41acd313c2",
        folder: "gemma-4-e4b-it-4bit",
        files: [
            "chat_template.jinja": .init(17336, "2f1b4d75d067bae3fe44e676721c7f077d243bc007156cb9c2f8b5836613d082"),
            "config.json": .init(6628, "780ccb3a514a5f1ced161d383f948fc22eca9b84b752ca19494f625bd9bad7a6"),
            "generation_config.json": .init(208, "d4226bbe3117d2d253ba4609720ba82c6c4ce4627a9a6ae05387c78983ac03de"),
            "model.safetensors": .init(
                5_146_800_534, "932b8271fc3fe65adcc78b96c10c6268bbfb13e8f67d1358727c0d6ee97e1eff"),
            "tokenizer.json": .init(32_169_626, "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f"),
            "tokenizer_config.json": .init(2740, "080d9e1aff284e2f6043889cd05367966f7c7b80e025fbc0b06745e218158656"),
        ])

    /// What Morse downloaded before Gemma 4 E2B. Kept so a Mac that still has it cleans with it
    /// until E2B loads (`DownloadedText`), and for the eval. Pinned when it was downloaded.
    static let qwen = PinnedModel(
        repo: "Qwen/Qwen3-1.7B-MLX-4bit", revision: "21457c6f51ed54a7c16e988c0844db973815c137",
        folder: "Qwen3-1.7B-MLX-4bit",
        files: [
            "config.json": .init(988, "4e95bb0b083bf4847aacc08e67c5d59410f45fff6f43889d6ff400511c243fa5"),
            "model.safetensors": .init(914316100, "42e688d626b3e144bf721af7517a82f3ea7e97bb5764fef1c89942bf9165072a"),
            "tokenizer.json": .init(11422654, "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4"),
            "tokenizer_config.json": .init(8311, "5fdfe1416aaa323832d52c5bd8624a6e9bba3e9acc6ca8104f017abc775e2368"),
        ])
}
