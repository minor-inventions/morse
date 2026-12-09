// swift-tools-version: 6.0
import PackageDescription

// Research only: the app's wake word stage (MorseWake) on prerecorded audio, never the
// microphone. Does speech said straight after the phrase come through, and what does
// listening cost in real time. See docs/research/wake-word.md.
let package = Package(
    name: "wake-stage",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../../../Packages/MorseKit")],
    targets: [
        .executableTarget(name: "wake-stage", dependencies: [.product(name: "MorseKit", package: "MorseKit")])
    ]
)
