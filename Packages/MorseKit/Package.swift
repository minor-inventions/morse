// swift-tools-version: 6.0
import PackageDescription

// Every target is in one layer below. `scripts/boundaries.py` (in `just check`) checks the
// layers against each target's dependencies and imports, and reads these lists as plain text:
// keep them string literals.
//
// Shared services know nothing about any feature: they use only other shared services.
let services = [
    // App identity, logs, clocks, audio samples, motion timing and edit distance.
    "MorseCore",
    "MorseAudio",  // The mic, recording and playing audio.
    "MorseTextCore",  // Transcript rules in Blood, shared with other platforms (Core/, built by scripts/core.sh).
    "MorseText",  // Transcript edits, spelling and formatting without a model runtime.
    "MorseTranscribe",  // The transcribe.cpp speech runtime, prebuilt by its authors. Only MorseSpeech uses it.
    "MorseSpeech",  // Speech engines and shared local models.
    "MorseModels",  // Model providers, keys and ChatGPT sign-in; each feature keeps its own model choice.
    "MorseKeys",  // Hotkeys.
    "MorseContext",  // What's on screen and in front: Accessibility, the screen picture, privacy.
    "MorseSearch",  // Search the folders a user chooses on this Mac.
    "MorseCalendar",  // The Mac's calendars through EventKit, and the days and times people say.
    "MorseOverlay",  // Drawing over the screen.
    "MorseVisuals",  // Validated visual answers and layout.
    "MorseAgentWaiting",  // Coding agents saying they're done or need you: the message, the socket, the list.
]
// Features use shared services, never another feature or the shell.
let features = [
    "dictation": ["MorseDictation", "MorseMacPaste"],
    "assistant": ["MorseDo", "MorseDecide"],
    "meetings": ["MorseMeetings"],
]
// The app owns take privacy, presentation, history and settings. It connects features.
let shell = ["MorseShell"]
// Tools and tests may use anything. MorseBenchmarks runs only in Debug Morse Dev.
let tools = [
    "MorseBenchmarks", "MorseClips", "MorseEval", "morse-eval", "morse-record", "morse-do", "morse-decide",
    "morse-notify", "morse-meetings", "MorseKitTests",
]
// A feature-to-feature dependency allowed for now, as "From -> To", each with the change
// that removes it. The check fails on one that no longer exists, so the list only shrinks.
let grandfathered: [String] = []

let layered = services + features.sorted { $0.key < $1.key }.flatMap(\.value) + shell
// The benchmark module contains no declarations in Release.
let app = layered + ["MorseBenchmarks"]

let modelCore = Target.Dependency.product(name: "MorseModelCore", package: "MorseShared")
let chatGPT = Target.Dependency.product(name: "MorseChatGPT", package: "MorseShared")
let safety = Target.Dependency.product(name: "MorseSafety", package: "MorseShared")

let package = Package(
    name: "MorseKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MorseKit", targets: app),
        // Also used by Tools/speech-bench.
        .library(name: "MorseEval", targets: ["MorseEval"]),
        // The helper inside Morse.app links only this (project.yml), so it starts in milliseconds.
        .library(name: "MorseAgentWaiting", targets: ["MorseAgentWaiting"]),
    ],
    dependencies: [
        .package(path: "../MorseShared"),
        .package(path: "../TinyASR"),
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.4"),
        // Cohere Transcribe 2 Nano runs on MLX. Exact
        // versions: a model runtime only moves in a PR that measures it again.
        .package(url: "https://github.com/Neywa-Labs/mlx-audio-swift.git", exact: "0.2.2"),
        .package(url: "https://github.com/ml-explore/mlx-swift.git", exact: "0.33.1"),
        // Shared local text model. The tokenizer already ships with mlx-audio-swift.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm.git", exact: "3.33.0"),
        .package(url: "https://github.com/huggingface/swift-transformers.git", exact: "1.4.0"),
    ],
    targets: [
        .target(name: "MorseCore"),
        .binaryTarget(name: "MorseTextCore", path: "Binaries/MorseTextCore.xcframework"),
        .target(name: "MorseText", dependencies: ["MorseTextCore"]),
        // transcribe.cpp 0.6.0, for Parakeet Unified. SwiftPM refuses a download that doesn't match.
        .binaryTarget(
            name: "MorseTranscribe",
            url:
                "https://github.com/handy-computer/transcribe.cpp/releases/download/v0.6.0/TranscribeCpp.xcframework.zip",
            checksum: "f28118bb9223a5165319fff039af5ba0c8d645b55840ea9644c7d9ca88363ccd"),
        .target(name: "MorseAudio", dependencies: ["MorseCore"]),
        .target(
            name: "MorseSpeech",
            dependencies: [
                "MorseTranscribe", "MorseCore", "MorseText", "MorseModels", modelCore,
                .product(name: "TinyASR", package: "TinyASR"),
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "MLXAudioSTT", package: "mlx-audio-swift"), .product(name: "MLX", package: "mlx-swift"),
                .product(name: "MLXVLM", package: "mlx-swift-lm"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ]),
        .target(name: "MorseContext"),
        .target(name: "MorseVisuals"),
        // Foundation only: `morse-notify` runs inside every agent's hook and must start fast.
        .target(name: "MorseAgentWaiting"),
        .target(name: "MorseSearch"),
        .target(name: "MorseCalendar"),
        .target(name: "MorseKeys"),
        .target(
            name: "MorseModels",
            dependencies: ["MorseCore", "MorseContext", modelCore, chatGPT]),
        .target(
            name: "MorseDictation",
            dependencies: ["MorseAudio", "MorseCore", "MorseSpeech", "MorseText", "MorseContext", "MorseModels"],
            resources: [.copy("Resources/starter-words.txt"), .copy("Resources/starter-code-only.txt")]),
        .target(name: "MorseMacPaste", dependencies: ["MorseCore", "MorseDictation"]),
        // Notes on calls: noticing one, recording both sides, who said what, the write-up.
        .target(
            name: "MorseMeetings",
            dependencies: ["MorseAudio", "MorseContext", "MorseCore", "MorseModels", "MorseText"]),
        // Presentation, history and app settings. Only the shell connects features.
        .target(
            name: "MorseShell",
            dependencies: [
                "MorseAudio", "MorseContext", "MorseCore", "MorseDictation", "MorseDo", "MorseMeetings", "MorseModels",
                "MorseSpeech", "MorseText", "MorseMacPaste", "MorseVisuals", "MorseSearch",
            ],
            resources: [
                .copy("Resources/TinyASR-LICENSE.txt"), .copy("Resources/Silero-LICENSE.txt"),
                .copy("Resources/MorseIntent.mlpackage"), .copy("Resources/intent-schema.json"),
                .copy("Resources/intent-vocab.txt"), .copy("Resources/BERT-LICENSE.txt"),
                .copy("Resources/INTENT-NOTICES.txt"), .copy("Resources/BLOOD-NOTICES.txt"),
                .copy("Resources/TRANSCRIBE-NOTICES.txt"),
                .copy("Resources/MacTaskIntent.mlpackage"),
            ]),
        // Marks drawn over the screen: circles, arrows, labels.
        .target(name: "MorseOverlay", dependencies: ["MorseCore"]),
        // The computer-use agent: the command grammar, the planner's turn, the run, the dry
        // run, the live executor and its safety gate. Shared services only, no other feature.
        .target(
            name: "MorseDo",
            dependencies: ["MorseSearch", "MorseCalendar", "MorseContext", "MorseCore", "MorseDecide", "MorseModels"]),
        // The assistant's quick typed questions (is this risky, did that step work): rules
        // first, a decision model only for what they're unsure of.
        .target(name: "MorseDecide", dependencies: ["MorseCore", "MorseModels", safety]),
        .target(
            name: "MorseBenchmarks",
            dependencies: [
                "MorseCore", "MorseContext", "MorseDo", "MorseModels", "MorseSpeech", "MorseClips", "MorseShell",
                "MorseCalendar",
            ]),
        .target(name: "MorseClips", dependencies: ["MorseCore"]),
        .target(name: "MorseEval", dependencies: ["MorseCore", "MorseClips"]),
        .executableTarget(
            name: "morse-eval",
            dependencies: [
                "MorseCore", "MorseSpeech", "MorseText", "MorseContext", "MorseModels", "MorseDictation", "MorseDo",
                "MorseEval",
                "MorseShell",
            ]),
        .executableTarget(name: "morse-record", dependencies: ["MorseCore", "MorseAudio", "MorseEval"]),
        // The agent from the command line (`just do`).
        .executableTarget(name: "morse-do", dependencies: ["MorseCore", "MorseDecide", "MorseDo", "MorseModels"]),
        // A coding agent's hook calls this to say a session is done or needs you. Shipped in
        // Morse.app/Contents/Helpers (project.yml); ADR 0093.
        .executableTarget(name: "morse-notify", dependencies: ["MorseAgentWaiting"]),
        // Writes up made-up calls for `just meeting-eval`.
        .executableTarget(name: "morse-meetings", dependencies: ["MorseCore", "MorseMeetings", "MorseSpeech"]),
        // The decision judgment set's runner (`just decide-eval`).
        .executableTarget(name: "morse-decide", dependencies: ["MorseDecide", "MorseModels"]),
        .testTarget(
            name: "MorseKitTests",
            dependencies: layered.map { .target(name: $0) } + [
                "MorseEval", "MorseBenchmarks", "morse-notify", "morse-decide", modelCore, chatGPT,
                .product(name: "MorseCompanion", package: "MorseShared"),
                // WordCheckTests compares Morse's word check with FluidAudio's own answer.
                .product(name: "FluidAudio", package: "FluidAudio"),
            ]),
    ]
)
