import Foundation
import Testing

@testable import MorseCore
@testable import MorseModels

private extension TestReport {
    init(output: String, exit: Int32) {
        var stream = Output()
        stream.append(Data(output.utf8))
        self = stream.finish(exit: exit)
    }
}

@Suite struct ProjectCheckTests {
    @Test("Two suites can fail tests with the same display name")
    func duplicateTitles() {
        func failure(_ file: String) -> String {
            """
            ✘ Test "Save" recorded an issue at \(file).swift:12:4: Expectation failed
            ✘ Test "Save" failed after 0.02 seconds.

            """
        }
        let a = TestReport(output: failure("Editor"), exit: 1)
        let b = TestReport(output: failure("Files"), exit: 1)
        let both = TestReport(output: failure("Editor") + failure("Files"), exit: 1)
        #expect(both.failures.count == 2)
        #expect(b.newFailures(since: a) == b.failures)
        #expect(both.newFailures(since: a) == b.failures)
        #expect(both.newFailures(since: both).isEmpty)

        let passed = "✔ Test \"Save\" passed after 0.01 seconds."
        let before = TestReport(output: failure("Editor") + passed, exit: 1)
        let after = TestReport(output: "➜ Test \"Save\" skipped.\n" + passed, exit: 0)
        #expect(after.recovered(since: before).isEmpty)
        #expect(after.recovered(since: a).isEmpty)
        #expect(TestReport(output: passed, exit: 0).recovered(since: before).isEmpty)
    }

    @Test("A pickup fix can introduce a different failure even when the failure count stays flat")
    func regression() throws {
        func report(_ test: String) -> TestReport {
            TestReport(
                output: """
                    ✘ Test "\(test)" recorded an issue at CheckoutTests.swift:32:9: Expectation failed: (actual → 12) == 0
                    ✘ Test "\(test)" failed after 0.012 seconds with 1 issue.
                    ✘ Test run with 2 tests in 1 suite failed after 0.014 seconds with 1 issue.
                    """, exit: 1)
        }
        let pickup = report("Pickup is free")
        let express = report("Express includes shipping")
        #expect(express.status == .failed)
        #expect(express.count == 2)
        #expect(express.failures.first?.comparison?.actual == "12")
        #expect(express.failures.first?.comparison?.expected == "0")
        #expect(express.newFailures(since: TestReport(output: "Build failed", exit: 1)).isEmpty)
        #expect(express.newFailures(since: pickup).map(\.name) == ["Express includes shipping"])
        #expect(express.newFailures(since: express).isEmpty)
        #expect(express.failures.first?.detail.contains("CheckoutTests.swift:32:9") == true)
    }

    @Test("Only a completed run reporting at least one test and a zero exit can be marked passed")
    func evidence() {
        let line = "✔ Test run with 24 tests in 4 suites passed after 0.17 seconds."
        #expect(TestReport(output: line, exit: 0).status == .passed)
        #expect(TestReport(output: line, exit: 1).status == .failed)
        #expect(TestReport(output: "Looks good!", exit: 0).status == .unknown)
        #expect(TestReport(output: "Test run with 0 tests passed after 0.1 seconds.", exit: 0).status == .unknown)
        #expect(TestReport(output: "✘ Test run with 1 test failed after 0.1 seconds.", exit: 0).status == .failed)
        #expect(
            TestReport(output: "Executed 12 tests, with 0 failures (0 unexpected) in 4.1 seconds", exit: 0).count == 12)
    }

    @Test("A failing line opens only a file the reviewer already picked")
    func link() throws {
        let project = try SampleProject()
        defer { project.close() }
        let report = TestReport(
            output: "✘ Test pickup() recorded an issue at Checkout.swift:2:5: mismatch", exit: 1)
        let failure = try #require(report.failures.first)
        #expect(try failure.location(in: [project.source])?.line == 2)
        #expect(failure.location(in: []) == nil)
        let nested = project.root.appending(path: "Sources/Shop/Checkout.swift")
        try FileManager.default.createDirectory(
            at: nested.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("let total = 40".utf8).write(to: nested)
        let source = try CodingSource(project: project.root, file: nested)
        let module = TestReport(
            output: "✘ Test pickup() recorded an issue at Shop/Checkout.swift:2:5: mismatch", exit: 1)
        #expect(module.failures.first?.location(in: [source])?.line == 2)
        let other = TestReport(output: "Tests/Checkout.swift:7: error: -[Shop testA] : failed", exit: 1)
        #expect(other.failures.first?.location(in: [source]) == nil)
        #expect(try failure.location(in: [source, project.source]) == nil)
        let test = TestReport(output: "Other.swift:7: error: -[Shop testA] : failed", exit: 1)
        #expect(try test.failures.first?.location(in: [project.source]) == nil)
        let absolute = TestReport(output: "\(project.file.path):7: error: -[Shop testA] : failed", exit: 1)
        let excerpt = try #require(absolute.failures.first?.excerpt(in: project.root))
        #expect(excerpt == "Checkout.swift:7: error: -[Shop testA] : failed")
    }

    @Test("Skipped tests cannot count as passing evidence")
    func skipped() {
        let none = "Executed 12 tests, with 12 tests skipped and 0 failures"
        #expect(TestReport(output: none, exit: 0).status == .unknown)
        let mixed = "Executed 4 tests, with 2 tests skipped and 0 failures"
        #expect(TestReport(output: mixed, exit: 0).headline == "2 tests passed")
        let skipped = """
            ↷ Test "Integration" skipped.
            ✔ Test run with 1 test in 1 suite passed after 0.01 seconds.
            """
        #expect(TestReport(output: skipped, exit: 0).status == .unknown)
    }

    @Test("Read new failures from Swift diagnostics without speaking arbitrary log text")
    func readResult() {
        let before = TestReport(output: "✔ Test run with 2 tests passed after 1 second.", exit: 0)
        let after = TestReport(
            output: """
                ✘ Test "Express" recorded an issue at CheckoutTests.swift:9:5: Expectation failed: charged == 52
                ↳ charged == 52 → false
                ↳   unrelated → 15
                ↳   charged → 40
                text that should stay out of the readout
                """, exit: 1)
        #expect(after.readout(since: before) == "1 new failing test. Expected 52, got 40.")
        #expect(before.readout(since: after) == "2 tests passed.")
        #expect(after.readout(since: nil) == "1 failing test. Expected 52, got 40.")
    }

    @Test("Xcode uses a private-use symbol on diagnostic lines and reports the test that recovered")
    func xcode() {
        let prior = TestReport(output: "✘ Test \"Pickup\" failed after 0.01 seconds.", exit: 1)
        let current = TestReport(
            output: """
                ✔ Test "Pickup" passed after 0.01 seconds.
                ✘ Test "Express" recorded an issue at CheckoutTests.swift:9:5: Expectation failed: charged == 52
                \u{100135}  charged == 52 → false
                \u{100135}    charged → 40
                """, exit: 1)
        #expect(current.failures.first?.comparison?.actual == "40")
        #expect(current.failures.first?.comparison?.expected == "52")
        #expect(current.recovered(since: prior) == ["Pickup"])
        #expect(
            TestReport(output: "✔ Test run with 1 test passed after 0.1s.", exit: 0).recovered(since: prior).isEmpty)
        let rerun = TestReport(output: current.output + "\n✘ Test \"Pickup\" failed after 1 second.", exit: 1)
        #expect(rerun.recovered(since: prior).isEmpty)
        let skipped = "➜ Test \"Integration\" skipped.\n✔ Test run with 1 test passed after 1 second."
        #expect(TestReport(output: skipped, exit: 0).status == .unknown)
    }

    @Test("XCTest failure names survive terminal colors and a truncated log")
    func testName() {
        let log =
            String(repeating: "log\n", count: 30_000)
            + "\u{1b}[31mTest Case '-[ShopTests testPickup]' failed (0.1s)\u{1b}[0m"
        let report = TestReport(output: log, exit: 1)
        #expect(report.failures.first?.name == "-[ShopTests testPickup]")
        #expect(report.output.utf8.count <= 65_536)
        #expect(!report.output.contains("\u{1b}"))
    }

    @Test("A long run never loses earlier skips or failures beyond the displayed tail")
    func verboseRun() {
        let skipped = String(repeating: "➜ Test \"Integration\" skipped.\n", count: 3000)
        let empty = TestReport(output: skipped + "✔ Test run with 3000 tests passed after 1 second.", exit: 0)
        #expect(empty.status == .unknown)
        let first = "✘ Test \"Express\" failed after 0.01 seconds.\n"
        let second = "✘ Test \"Pickup\" failed after 0.02 seconds.\n"
        let before = TestReport(output: first + String(repeating: "test log\n", count: 9_000) + second, exit: 1)
        #expect(!before.output.contains("Express"))
        #expect(before.failures.count == 2)
        #expect(TestReport(output: first + second, exit: 1).newFailures(since: before).isEmpty)
    }

    @Test("A command that runs XCTest and Swift Testing counts both suites once across split reads")
    func mixed() {
        var result = TestReport.Output()
        for part in [
            "Executed 2 tests, with 0 failures\nExecuted 3 tests, with 0 fail", "ures\n✔ Test run with 12 te",
            "sts in 1 suite passed after 1 second.",
        ] { result.append(Data(part.utf8)) }
        #expect(result.finish(exit: 0).count == 15)
    }
}

@Suite struct ProjectCheckRunTests {
    private func setup(_ script: String) throws -> (SampleProject, ProjectCheck) {
        let project = try SampleProject()
        let file = project.root.appendingPathComponent("justfile")
        try Data("test:\n    echo tests".utf8).write(to: file)
        let fixture = project.root.appendingPathComponent("fake-just")
        try Data(
            """
            #!/bin/sh
            test "$#" = 1 && test "$1" = test && test -f Checkout.swift || exit 2
            \(script)
            """.utf8
        ).write(to: fixture)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.path)
        return (project, try #require(ProjectCheck(project: project.root, just: fixture)))
    }

    @Test("Run only the fixed test recipe in the selected folder, with bounded output")
    func run() async throws {
        let (project, check) = try setup(
            """
            i=0; while [ "$i" -lt 5000 ]; do printf 'another line of output\\n'; i=$((i+1)); done
            echo '✔ Test run with 7 tests passed after 0.05 seconds.' >&2
            """)
        defer { project.close() }
        #expect(check.command == "just test")
        let report = try await check.run()
        #expect(report.count == 7 && report.status == .passed)
        #expect(report.output.utf8.count <= 65_536)
    }

    @Test("A failing process wins over any success in the output")
    func failing() async throws {
        let (project, check) = try setup("echo '✔ Test run with 7 tests passed after 0.05 seconds.'; exit 5")
        defer { project.close() }
        let report = try await check.run()
        #expect(report.status == .failed && report.exit == 5)
    }

    @Test("Stopping a test run never yields a pass")
    func cancel() async throws {
        let (project, check) = try setup("exec /bin/sleep 30")
        defer { project.close() }
        let task = Task { try await check.run() }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }

    @Test("Stop also ends a test child that ignored shutdown after its parent exited")
    func childStops() async throws {
        let (project, check) = try setup(
            """
            trap 'exit 0' TERM
            (
              trap '' TERM
              exec 3<child-gate
              read -r value <&3
            ) &
            wait
            """)
        defer { project.close() }
        // Hold the child at a pipe until it is stopped. This works even when
        // the test runner is paused by the scheduler for several seconds.
        let gate = project.root.appendingPathComponent("child-gate").path
        try #require(mkfifo(gate, 0o600) == 0)
        func writer() -> Int32 { open(gate, O_WRONLY | O_NONBLOCK | O_CLOEXEC) }
        let task = Task { try await check.run() }
        defer { task.cancel() }
        var fd = writer()
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while fd < 0, .now < deadline {
            try await Task.sleep(for: .milliseconds(20))
            fd = writer()
        }
        try #require(fd >= 0)
        defer { close(fd) }
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        let end = ContinuousClock.now.advanced(by: .seconds(2))
        while .now < end {
            let probe = writer()
            if probe < 0 { return }
            close(probe)
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("The test child still has the pipe open after Stop")
    }
}
