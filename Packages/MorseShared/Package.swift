// swift-tools-version: 6.0
import PackageDescription

// Keep the phone and its widget independent of the Mac's speech and model runtimes.
let package = Package(
    name: "MorseShared",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "MorseDesign", targets: ["MorseDesign"]),
        .library(name: "MorseCompanion", targets: ["MorseCompanion"]),
        .library(name: "MorseModelCore", targets: ["MorseModelCore"]),
        .library(name: "MorseChatGPT", targets: ["MorseChatGPT"]),
        .library(name: "MorseSafety", targets: ["MorseSafety"]),
    ],
    targets: [
        .target(name: "MorseDesign"),
        .target(name: "MorseCompanion", dependencies: ["MorseDesign"]),
        .target(name: "MorseModelCore"),
        .target(name: "MorseSafety"),
        .target(name: "MorseChatGPT", dependencies: ["MorseModelCore"]),
    ]
)
