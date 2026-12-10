// swift-tools-version: 6.0
import PackageDescription

// Research only: how long an assistant turn takes, stage by stage, on prerecorded audio
// (never the microphone), and how well an end-of-turn model tells a finished question
// from a pause. See README.md and docs/adr/0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md.
let package = Package(
    name: "turn-bench",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../../Packages/MorseKit")],
    targets: [
        .executableTarget(name: "turn-bench", dependencies: [
            .product(name: "MorseKit", package: "MorseKit"), .product(name: "MorseEval", package: "MorseKit"),
        ])
    ]
)
