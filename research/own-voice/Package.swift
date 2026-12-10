// swift-tools-version: 6.0
import PackageDescription

// Research only: runs the on-Mac models the own-voice bench compares (Kokoro and Phonon to
// render Morse's voices, CAM++ speaker embeddings, LocalVQE echo cancellation, Parakeet) over
// files that bench.py writes. Never opens the microphone. See README.md.
let package = Package(
    name: "own-voice-bench",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../../Packages/MorseKit"),
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.4"),
    ],
    targets: [
        .executableTarget(
            name: "own-voice-bench",
            dependencies: [
                .product(name: "MorseKit", package: "MorseKit"),
                .product(name: "FluidAudio", package: "FluidAudio"),
            ])
    ]
)
