// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MorseKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(
            name: "MorseKit",
            targets: [
                "MorseControl", "MorseCore", "MorseAudio", "MorseSpeech", "MorseContext", "MorseInsert",
                "MorseKeys", "MorseModels", "MorseCodeWords", "MorsePipeline", "MorseWake", "MorseVoice",
                "MorseAgent", "MorseOverlay", "MorseLocator",
            ]),
        // For tools outside the app, like Tools/speech-bench. The app doesn't link it.
        .library(name: "MorseEval", targets: ["MorseEval"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.4"),
        // The wake word's model runs on ONNX Runtime (docs/adr/0020-wake-word-in-the-app.md).
        .package(url: "https://github.com/tryAGI/onnxruntime-swift-package-manager", exact: "1.24.2"),
        // Cohere Transcribe 2 Nano runs on MLX (docs/adr/0030-cohere-nano-runs-on-mlx-in-morsespeech-as-a-spee.md). Exact
        // versions: a model runtime only moves in a PR that measures it again.
        .package(url: "https://github.com/Neywa-Labs/mlx-audio-swift.git", exact: "0.2.2"),
        .package(url: "https://github.com/ml-explore/mlx-swift.git", exact: "0.33.1"),
        // Shared local text model. The tokenizer already ships with mlx-audio-swift.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm.git", exact: "3.33.0"),
        .package(url: "https://github.com/huggingface/swift-transformers.git", exact: "1.4.0"),
    ],
    targets: [
        .target(name: "MorseCore", resources: [.copy("Resources/starter-words.txt")]),
        .target(name: "MorseAudio", dependencies: ["MorseCore"]),
        .target(
            name: "MorseSpeech",
            dependencies: [
                "MorseCore", "MorseModels", .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "MLXAudioSTT", package: "mlx-audio-swift"), .product(name: "MLX", package: "mlx-swift"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ]),
        .target(name: "MorseContext", dependencies: ["MorseCore"]),
        .target(name: "MorseControl", dependencies: ["MorseCore", "MorseContext", "MorseModels"]),
        .target(name: "MorseInsert", dependencies: ["MorseCore"]),
        .target(name: "MorseKeys"),
        .target(name: "MorseModels", dependencies: ["MorseCore"]),
        .target(name: "MorseCodeWords", dependencies: ["MorseCore"]),
        .target(
            name: "MorsePipeline",
            dependencies: ["MorseCore", "MorseSpeech", "MorseContext", "MorseModels", "MorseCodeWords"]),
        .target(
            name: "MorseWake",
            dependencies: [
                "MorseCore", "MorseAudio", .product(name: "onnxruntime", package: "onnxruntime-swift-package-manager"),
            ],
            exclude: ["LiveKit/README.md"],
            resources: [.copy("Resources/WakeWord"), .copy("Resources/TurnEnd")]),
        // The assistant's voice and glue (docs/adr/0023-the-assistant-is-a-chain-of-replaceable-stages-i.md).
        .target(name: "MorseVoice", dependencies: ["MorseCore"]),
        .target(
            name: "MorseAgent",
            dependencies: ["MorseCore", "MorseModels", "MorseVoice", "MorseOverlay", "MorseLocator"]),
        // Marks on the screen while Morse answers (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md).
        .target(name: "MorseOverlay", dependencies: ["MorseCore", "MorseLocator"]),
        // Finds what a mark names on screen: Accessibility, then text read off the picture
        // (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md).
        .target(name: "MorseLocator", dependencies: ["MorseCore"]),
        .target(name: "MorseEval", dependencies: ["MorseCore"]),
        .executableTarget(
            name: "morse-eval",
            dependencies: [
                "MorseCore", "MorseSpeech", "MorseContext", "MorseModels", "MorseCodeWords", "MorsePipeline",
                "MorseEval",
            ]),
        .executableTarget(name: "morse-record", dependencies: ["MorseCore", "MorseAudio", "MorseEval"]),
        // Films marks over a mock window offscreen, for PRs (`just marks-film`).
        .executableTarget(
            name: "morse-marks",
            dependencies: ["MorseCore", "MorseOverlay", "MorseAgent", "MorseLocator", "MorseModels"]),
        // The locator benchmark's runner (research/assistant/locator/).
        .executableTarget(name: "morse-locate", dependencies: ["MorseCore", "MorseLocator"]),
        .executableTarget(name: "morse-must-not-act", dependencies: ["MorseCore", "MorseModels", "MorseAgent"]),
        // Where the assistant's waits went, from the turns file (`just turn-times`).
        .executableTarget(name: "morse-turns", dependencies: ["MorseCore"]),
        .testTarget(
            name: "MorseKitTests",
            dependencies: [
                "MorseControl", "MorseCore", "MorseAudio", "MorseSpeech", "MorseContext", "MorseInsert",
                "MorseKeys", "MorseModels", "MorseCodeWords", "MorsePipeline", "MorseEval", "MorseWake", "MorseVoice",
                "MorseAgent", "MorseOverlay", "MorseLocator",
            ],
            // Recorded clips for the echo canceller (research/own-voice/fixture.py, ADR 0044).
            resources: [.copy("Resources/Echo")]),
    ]
)
