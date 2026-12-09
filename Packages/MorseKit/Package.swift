// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MorseKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MorseKit", targets: [
                "MorseCore", "MorseAudio", "MorseSpeech", "MorseContext", "MorseInsert", "MorseKeys", "MorseModels",
                "MorseCodeWords", "MorsePipeline", "MorseWake", "MorseVoice", "MorseAgent", "MorseOverlay",
            ]),
        // For tools outside the app, like Tools/speech-bench. The app doesn't link it.
        .library(name: "MorseEval", targets: ["MorseEval"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.4"),
        // The wake word's model runs on ONNX Runtime (docs/adr/0020-wake-word-in-the-app.md).
        .package(url: "https://github.com/tryAGI/onnxruntime-swift-package-manager", exact: "1.24.2"),
    ],
    targets: [
        .target(name: "MorseCore", resources: [.copy("Resources/starter-words.txt")]),
        .target(name: "MorseAudio", dependencies: ["MorseCore"]),
        .target(name: "MorseSpeech", dependencies: ["MorseCore", .product(name: "FluidAudio", package: "FluidAudio")]),
        .target(name: "MorseContext", dependencies: ["MorseCore"]),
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
            resources: [.copy("Resources/WakeWord")]),
        // The assistant's voice and glue (docs/adr/0023-the-assistant-is-a-chain-of-replaceable-stages-i.md).
        .target(name: "MorseVoice", dependencies: ["MorseCore"]),
        .target(name: "MorseAgent", dependencies: ["MorseCore", "MorseModels", "MorseVoice", "MorseOverlay"]),
        // Marks on the screen while Morse answers (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md).
        .target(name: "MorseOverlay", dependencies: ["MorseCore"]),
        .target(name: "MorseEval", dependencies: ["MorseCore"]),
        .executableTarget(
            name: "morse-eval",
            dependencies: [
                "MorseCore", "MorseSpeech", "MorseContext", "MorseModels", "MorseCodeWords", "MorsePipeline",
                "MorseEval",
            ]),
        .executableTarget(name: "morse-record", dependencies: ["MorseCore", "MorseAudio", "MorseEval"]),
        // Films marks over a mock window offscreen, for PRs (`just marks-film`).
        .executableTarget(name: "morse-marks", dependencies: ["MorseCore", "MorseOverlay", "MorseAgent"]),
        .testTarget(
            name: "MorseKitTests",
            dependencies: [
                "MorseCore", "MorseAudio", "MorseSpeech", "MorseContext", "MorseInsert", "MorseKeys", "MorseModels",
                "MorseCodeWords", "MorsePipeline", "MorseEval", "MorseWake", "MorseVoice", "MorseAgent", "MorseOverlay",
            ]),
    ]
)
