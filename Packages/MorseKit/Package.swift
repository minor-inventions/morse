// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MorseKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MorseKit", targets: [
                "MorseCore", "MorseAudio", "MorseSpeech", "MorseContext", "MorseInsert", "MorsePipeline",
            ]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.4"),
    ],
    targets: [
        .target(name: "MorseCore"),
        .target(name: "MorseAudio", dependencies: ["MorseCore"]),
        .target(name: "MorseSpeech", dependencies: ["MorseCore", .product(name: "FluidAudio", package: "FluidAudio")]),
        .target(name: "MorseContext", dependencies: ["MorseCore"]),
        .target(name: "MorseInsert", dependencies: ["MorseCore"]),
        .target(name: "MorsePipeline", dependencies: ["MorseCore", "MorseSpeech", "MorseContext"]),
        .target(name: "MorseEval", dependencies: ["MorseCore"]),
        .executableTarget(name: "morse-eval", dependencies: ["MorseCore", "MorseSpeech", "MorsePipeline", "MorseEval"]),
        .executableTarget(name: "morse-record", dependencies: ["MorseCore", "MorseAudio", "MorseEval"]),
        .testTarget(
            name: "MorseKitTests",
            dependencies: [
                "MorseCore", "MorseAudio", "MorseSpeech", "MorseContext", "MorseInsert", "MorsePipeline", "MorseEval",
            ]),
    ]
)
