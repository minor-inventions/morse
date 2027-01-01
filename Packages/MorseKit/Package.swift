// swift-tools-version: 6.0
import PackageDescription

// Every target is in one layer below. `scripts/boundaries.py` (in `just check`) checks the
// layers against each target's dependencies and imports, and reads these lists as plain text:
// keep them string literals.
//
// Shared services know nothing about any feature: they use only other shared services.
let services = [
    // App identity, logs, clocks, audio samples, the typeface, motion timing and edit distance.
    "MorseCore",
    "MorseAudio",  // The mic, recording and playing audio.
    "MorseTextCore",  // Transcript rules in Blood, shared with other platforms (Core/, built by scripts/core.sh).
    "MorseText",  // Transcript edits, spelling and formatting without a model runtime.
    "MorseSpeech",  // Speech engines and shared local models.
    "MorseModels",  // Model providers, keys and ChatGPT sign-in; each feature keeps its own model choice.
    "MorseKeys",  // Hotkeys.
    "MorseContext",  // What's in front, and the field and text the cursor is in: Accessibility.
    "MorseSearch",  // Search apps, and the folders a user chooses, on this Mac.
    "MorseAgentWaiting",  // Coding agents saying they're done or need you: the message, the socket, the list.
]
// Features use shared services, never another feature or the shell.
let features = [
    "dictation": ["MorseDictation", "MorseMacPaste"],
    "meetings": ["MorseMeetings"],
]
// The app owns take privacy, presentation, history and settings. It connects features.
let shell = ["MorseShell"]
// Tools and tests may use anything.
let tools = [
    "MorseClips", "MorseEval", "morse-eval", "morse-record", "morse-notify", "morse-meetings", "MorseKitTests",
]
// A feature-to-feature dependency allowed for now, as "From -> To", each with the change
// that removes it. The check fails on one that no longer exists, so the list only shrinks.
let grandfathered: [String] = []

let layered = services + features.sorted { $0.key < $1.key }.flatMap(\.value) + shell

let modelCore = Target.Dependency.product(name: "MorseModelCore", package: "MorseShared")
let chatGPT = Target.Dependency.product(name: "MorseChatGPT", package: "MorseShared")

let package = Package(
    name: "MorseKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MorseKit", targets: layered),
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
        .target(name: "MorseCore", dependencies: ["MorseTextCore"]),
        .binaryTarget(name: "MorseTextCore", path: "Binaries/MorseTextCore.xcframework"),
        .target(name: "MorseText", dependencies: ["MorseTextCore"]),
        .target(name: "MorseAudio", dependencies: ["MorseCore"]),
        .target(
            name: "MorseSpeech",
            dependencies: [
                "MorseCore", "MorseText", "MorseModels", modelCore,
                .product(name: "TinyASR", package: "TinyASR"),
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "MLXAudioSTT", package: "mlx-audio-swift"), .product(name: "MLX", package: "mlx-swift"),
                .product(name: "MLXVLM", package: "mlx-swift-lm"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ]),
        .target(name: "MorseContext"),
        // Foundation only: `morse-notify` runs inside every agent's hook and must start fast.
        .target(name: "MorseAgentWaiting"),
        .target(name: "MorseSearch"),
        .target(name: "MorseKeys", dependencies: ["MorseTextCore"]),
        .target(
            name: "MorseModels",
            dependencies: ["MorseCore", "MorseContext", modelCore, chatGPT]),
        .target(
            name: "MorseDictation",
            dependencies: [
                "MorseAudio", "MorseCore", "MorseSpeech", "MorseText", "MorseContext", "MorseModels", "MorseTextCore",
            ],
            resources: [.copy("Resources/starter-words.txt"), .copy("Resources/starter-code-only.txt")]),
        .target(name: "MorseMacPaste", dependencies: ["MorseCore", "MorseDictation"]),
        // Notes on calls: noticing one, recording both sides, who said what, the write-up.
        .target(
            name: "MorseMeetings",
            dependencies: [
                "MorseAudio", "MorseContext", "MorseCore", "MorseModels", "MorseText", "MorseTextCore", modelCore,
            ]),
        // Presentation, history and app settings. Only the shell connects features.
        .target(
            name: "MorseShell",
            dependencies: [
                "MorseAudio", "MorseContext", "MorseCore", "MorseDictation", "MorseMeetings", "MorseModels",
                "MorseSpeech", "MorseText", "MorseMacPaste", "MorseTextCore",
            ],
            resources: [
                .copy("Resources/TinyASR-LICENSE.txt"), .copy("Resources/Silero-LICENSE.txt"),
                .copy("Resources/BLOOD-NOTICES.txt"),
            ]),
        .target(name: "MorseClips", dependencies: ["MorseCore"]),
        .target(name: "MorseEval", dependencies: ["MorseCore", "MorseClips"]),
        .executableTarget(
            name: "morse-eval",
            dependencies: [
                "MorseCore", "MorseSpeech", "MorseText", "MorseContext", "MorseModels", "MorseDictation",
                "MorseEval",
            ]),
        .executableTarget(name: "morse-record", dependencies: ["MorseCore", "MorseAudio", "MorseEval"]),
        // A coding agent's hook calls this to say a session is done or needs you. Shipped in
        // Morse.app/Contents/Helpers (project.yml); ADR 0093.
        .executableTarget(name: "morse-notify", dependencies: ["MorseAgentWaiting"]),
        // Writes up made-up calls for `just meeting-eval`.
        .executableTarget(name: "morse-meetings", dependencies: ["MorseCore", "MorseMeetings", "MorseSpeech"]),
        .testTarget(
            name: "MorseKitTests",
            dependencies: layered.map { .target(name: $0) } + [
                "MorseEval", "morse-notify", modelCore, chatGPT,
                .product(name: "MorseCompanion", package: "MorseShared"),
                // WordCheckTests compares Morse's word check with FluidAudio's own answer.
                .product(name: "FluidAudio", package: "FluidAudio"),
            ]),
    ]
)
