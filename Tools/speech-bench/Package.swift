// swift-tools-version: 6.0
import PackageDescription

// A throwaway measuring tool, kept out of the app: it sends the eval clips to Parakeet,
// other local models (WhisperKit, FluidAudio, a Python worker) and Deepgram's streaming
// API, and prints how long each takes after the audio ends, and how accurate each is. `just speech-bench`. See
// docs/research/speech-providers.md for what it found. `--cloud` measures the cloud speech
// providers and voices with Savi's keys (CloudBench/, docs/research/speech-landscape.md §7).
let package = Package(
    name: "speech-bench",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../../Packages/MorseKit"),
        .package(path: "CloudBench"),
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", exact: "1.1.1"),
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.4"),
    ],
    targets: [
        .executableTarget(
            name: "speech-bench",
            dependencies: [
                // Includes MorseDictation so scoring runs the same spelling and rules as the app.
                .product(name: "MorseKit", package: "MorseKit"),
                .product(name: "MorseEval", package: "MorseKit"),
                .product(name: "WhisperKit", package: "WhisperKit"),
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "CloudBench", package: "CloudBench"),
            ])
    ]
)
