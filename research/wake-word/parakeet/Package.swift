// swift-tools-version: 6.0
import PackageDescription

// Research only, not built into the app: Morse's own speech model (Parakeet through
// MorseSpeech) used as a wake-word listener, so it can be scored next to the dedicated
// detectors in ../bench.py. See docs/research/wake-word.md.
let package = Package(
    name: "wake-parakeet",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../../../Packages/MorseKit"),
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.4"),
    ],
    targets: [
        .executableTarget(
            name: "wake-parakeet",
            dependencies: [
                .product(name: "MorseKit", package: "MorseKit"),
                .product(name: "FluidAudio", package: "FluidAudio"),
            ])
    ]
)
