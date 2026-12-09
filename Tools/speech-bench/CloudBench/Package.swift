// swift-tools-version: 6.0
import PackageDescription

// The cloud half of `just speech-bench --cloud`: one adapter per speech provider (speech to
// text and voices), the key lookup, the cost estimate. Foundation only, so its tests build in
// seconds: `swift test` here runs every adapter against a fake server on 127.0.0.1, and
// never reaches the internet or reads a key. Research code, never linked into the app.
let package = Package(
    name: "CloudBench",
    platforms: [.macOS(.v15)],
    products: [.library(name: "CloudBench", targets: ["CloudBench"])],
    targets: [
        .target(name: "CloudBench"),
        .testTarget(name: "CloudBenchTests", dependencies: ["CloudBench"]),
    ]
)
