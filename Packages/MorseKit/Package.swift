// swift-tools-version: 6.0
import PackageDescription

// Every target is in one layer below. `scripts/boundaries.py` (in `just check`) checks the
// layers against each target's dependencies and imports, and reads these lists as plain text:
// keep them string literals.
//
// Shared services know nothing about any feature: they use only other shared services.
let services = [
    // Basics every layer uses: logs, traces, clocks, audio sizes. Some feature parts still
    // live here until they move out: dictation's words and text rules, the assistant's timing.
    "MorseCore",
    "MorseAudio",  // The mic, recording and playing audio.
    "MorseSpeech",  // Speech engines and downloaded local models: one copy, shared.
    "MorseVoice",  // Voice output.
    "MorseModels",  // Model providers, keys and ChatGPT sign-in; each feature keeps its own model choice.
    "MorseKeys",  // Hotkeys.
    "MorseContext",  // What's on screen and in front: Accessibility, the screen picture, privacy.
    "MorseTurnTaking",  // The end of a spoken turn, and talking over the voice.
    "MorseOverlay",  // Drawing over the screen.
    "MorseLocator",  // Finding what a mark names on screen.
]
// Features use shared services, never another feature or the shell.
let features = [
    "dictation": ["MorsePipeline", "MorseCodeWords", "MorseInsert"],
    // MorseAgent and MorseControl are the old Ask and Control, which the rebuilt assistant replaces.
    "assistant": ["MorseAgent", "MorseControl", "MorseDo", "MorseDecide"],
]
// The app's own logic: which feature a take goes to. May use any feature.
let shell = ["MorseShell"]
// Tools and tests outside the app may use anything.
let tools = [
    "MorseEval", "morse-eval", "morse-record", "morse-marks", "morse-locate", "morse-must-not-act", "morse-turns",
    "morse-do", "morse-decide", "MorseKitTests",
]
// A feature-to-feature dependency allowed for now, as "From -> To", each with the change
// that removes it. The check fails on one that no longer exists, so the list only shrinks.
let grandfathered: [String] = []

let layered = services + features.sorted { $0.key < $1.key }.flatMap(\.value) + shell
// What the app links: every layered target but those it doesn't use yet. MorseDo runs only
// from morse-do, as dry runs.
let app = layered.filter { $0 != "MorseDo" }

let package = Package(
    name: "MorseKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MorseKit", targets: app),
        // For tools outside the app, like Tools/speech-bench. The app doesn't link it.
        .library(name: "MorseEval", targets: ["MorseEval"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.4"),
        // Smart Turn (the end of a spoken turn) runs on ONNX Runtime.
        .package(url: "https://github.com/tryAGI/onnxruntime-swift-package-manager", exact: "1.24.2"),
        // Cohere Transcribe 2 Nano runs on MLX. Exact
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
                "MorseCore", "MorseModels", "MorseVoice", .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "MLXAudioSTT", package: "mlx-audio-swift"), .product(name: "MLX", package: "mlx-swift"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                // The local decision model's Qwen3.5 backbone, vision tower and image processor.
                .product(name: "MLXVLM", package: "mlx-swift-lm"), .product(name: "MLXNN", package: "mlx-swift"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ]),
        .target(name: "MorseContext", dependencies: ["MorseCore"]),
        .target(name: "MorseControl", dependencies: ["MorseCore", "MorseContext", "MorseModels"]),
        .target(name: "MorseInsert", dependencies: ["MorseCore"]),
        .target(name: "MorseKeys"),
        .target(name: "MorseModels", dependencies: ["MorseCore", "MorseContext", "MorseVoice"]),
        .target(name: "MorseCodeWords", dependencies: ["MorseCore"]),
        .target(
            name: "MorsePipeline",
            dependencies: ["MorseCore", "MorseSpeech", "MorseContext", "MorseModels", "MorseCodeWords"]),
        // Routes each take to dictation or the assistant, by how it started.
        .target(name: "MorseShell", dependencies: ["MorseCore", "MorseContext", "MorsePipeline"]),
        // The end of a spoken turn, and talking over the voice.
        .target(
            name: "MorseTurnTaking",
            dependencies: [
                "MorseCore", .product(name: "onnxruntime", package: "onnxruntime-swift-package-manager"),
            ],
            resources: [.copy("Resources/TurnEnd")]),
        // The assistant's voice and glue.
        .target(name: "MorseVoice", dependencies: ["MorseCore"]),
        .target(
            name: "MorseAgent",
            dependencies: [
                "MorseCore", "MorseContext", "MorseModels", "MorseVoice", "MorseOverlay", "MorseLocator",
            ]),
        // Marks on the screen while Morse answers.
        .target(name: "MorseOverlay", dependencies: ["MorseCore", "MorseContext", "MorseLocator"]),
        // Finds what a mark names on screen: Accessibility, then text read off the picture.
        .target(name: "MorseLocator", dependencies: ["MorseCore", "MorseContext"]),
        // The computer-use agent: the command grammar, the planner's turn, the run, the
        // dry run. Platform targets only (screen reading, providers), no other feature.
        .target(name: "MorseDo", dependencies: ["MorseContext", "MorseModels"]),
        // The assistant's quick typed questions (is this risky, did that step work): rules
        // first, a decision model only for what they're unsure of.
        .target(name: "MorseDecide", dependencies: ["MorseCore", "MorseModels"]),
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
            dependencies: ["MorseCore", "MorseContext", "MorseOverlay", "MorseAgent", "MorseLocator", "MorseModels"]),
        // The locator benchmark's runner (research/assistant/locator/).
        .executableTarget(name: "morse-locate", dependencies: ["MorseCore", "MorseContext", "MorseLocator"]),
        .executableTarget(name: "morse-must-not-act", dependencies: ["MorseCore", "MorseModels", "MorseAgent"]),
        // The agent from the command line, dry runs only (`just do`).
        .executableTarget(name: "morse-do", dependencies: ["MorseDo", "MorseModels"]),
        // Where the assistant's waits went, from the turns file (`just turn-times`).
        .executableTarget(name: "morse-turns", dependencies: ["MorseCore"]),
        // The decision judgment set's runner (`just decide-eval`).
        .executableTarget(name: "morse-decide", dependencies: ["MorseDecide", "MorseModels", "MorseSpeech"]),
        .testTarget(
            name: "MorseKitTests",
            dependencies: layered.map { .target(name: $0) } + ["MorseEval"],
            // Recorded clips for the echo canceller (research/own-voice/fixture.py).
            resources: [.copy("Resources/Echo")]),
    ]
)
