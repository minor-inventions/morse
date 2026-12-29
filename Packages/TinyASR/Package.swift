// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TinyASR",
    platforms: [.macOS(.v15)],
    products: [.library(name: "TinyASR", targets: ["TinyASR"])],
    targets: [.binaryTarget(name: "TinyASR", path: "TinyASR.xcframework")])
