import Foundation
import Testing

@testable import MorseCore
@testable import MorseModels

/// `just checkout-demo`. A real Swift package and two deliberately fixed model
/// replies, so this exercises the local edit and test loop with no account or key.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_CHECKOUT_DEMO"] == "1"))
struct CheckoutDemoTests {
    @Test("Catch a regression when the failure count stays at one, then verify both delivery methods")
    func checkout() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        func write(_ path: String, _ contents: String) throws -> URL {
            let url = root.appendingPathComponent(path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url)
            return url
        }
        _ = try write(
            "Package.swift",
            """
            // swift-tools-version: 6.0
            import PackageDescription
            let package = Package(name: "Checkout", targets: [
                .target(name: "Checkout"),
                .testTarget(name: "CheckoutTests", dependencies: ["Checkout"]),
            ])
            """)
        let file = try write(
            "Sources/Checkout/Checkout.swift",
            """
            enum Delivery { case pickup, express }

            func total(_ subtotal: Int, _ delivery: Delivery) -> Int {
                return subtotal + 12
            }
            """)
        let tests = try write(
            "Tests/CheckoutTests/CheckoutTests.swift",
            """
            import Testing
            @testable import Checkout
            @Test("Pickup is free") func pickup() {
                let charged = total(40, .pickup)
                #expect(charged == 40)
            }
            @Test("Express includes shipping") func express() {
                let charged = total(40, .express)
                #expect(charged == 52)
            }
            """)
        let source = try CodingSource(project: root, file: file)
        let reference = try CodingSource(project: root, file: tests)
        let check = try #require(ProjectCheck(project: root))
        let initial = try await check.run()
        try #require(initial.failures.count == 1 && initial.failures[0].name == "Pickup is free")
        #expect(initial.failures[0].comparison?.actual == "52")
        #expect(initial.failures[0].comparison?.expected == "40")
        print("Before editing · \(initial.failures[0].detail)")

        let wrong = try CodingProposal(
            answer:
                #"{"summary":"Drop shipping","edits":[{"before":"return subtotal + 12","after":"return subtotal"}]}"#,
            source: source)
        try wrong.apply()
        let attempted = try await check.run()
        let regression = try #require(attempted.newFailures(since: initial).first)
        #expect(attempted.status == .failed && attempted.failures.count == 1)
        #expect(regression.name == "Express includes shipping")
        #expect(attempted.recovered(since: initial) == ["Pickup is free"])
        #expect(regression.location(in: [source, reference])?.line == 9)
        #expect(regression.comparison?.actual == "40")
        #expect(regression.comparison?.expected == "52")
        print("New failure · \(regression.detail)")
        try wrong.undo()
        try source.verify()

        let fix = try CodingProposal(
            answer: #"""
                {"summary":"Charge express only","edits":[
                  {"before":"return subtotal + 12","after":"return subtotal + (delivery == .express ? 12 : 0)"}
                ]}
                """#, source: source)
        try fix.apply()
        let verified = try await check.run()
        #expect(verified.status == .passed && verified.count == 2)
        #expect(verified.passingTests == ["Express includes shipping", "Pickup is free"])
        print("After correction · \(verified.headline)")
        try reference.verify()
    }
}
