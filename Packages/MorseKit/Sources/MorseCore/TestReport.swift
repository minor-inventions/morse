import Foundation

/// Evidence from a completed, user-requested local check. A model reply, a build
/// alone, or a shell saying "OK" can never set the test status.
public struct TestReport: Sendable {
    public enum Status: Sendable { case passed, failed, unknown }

    public struct Failure: Sendable, Equatable {
        public let name: String
        public let detail: String

        /// Swift Testing can put the value inline or on a separate diagnostic line.
        /// Only pair a numeric literal with the exact expression that was evaluated.
        public var comparison: (actual: String, expected: String)? {
            let lines = detail.split(whereSeparator: \.isNewline)
            guard let first = lines.first else { return nil }
            if let match = first.firstMatch(of: #/→ (-?\d+(?:\.\d+)?)\) == (-?\d+(?:\.\d+)?)\s*$/#) {
                return (String(match.1), String(match.2))
            }
            guard let test = first.firstMatch(of: #/Expectation failed: (.+?) == (-?\d+(?:\.\d+)?)\s*$/#)
            else { return nil }
            for line in lines.dropFirst() {
                if let value = line.wholeMatch(of: #/↳\s+(.+?) → (-?\d+(?:\.\d+)?)\s*/#), value.1 == test.1 {
                    return (String(value.2), String(test.2))
                }
            }
            return nil
        }

        /// Treat diagnostic paths as hints. Never resolve or open a path from the log.
        public func location(in files: [CodingSource]) -> (file: CodingSource, line: Int)? {
            guard let match = detail.firstMatch(of: #/([^/\s:]+\.[A-Za-z0-9]+):(\d+):/#),
                let line = Int(match.2), line > 0
            else { return nil }
            let choices = files.filter { $0.file.lastPathComponent == match.1 }
            guard choices.count == 1, let file = choices.first else { return nil }
            return (file, line)
        }
    }

    public let status: Status
    public let count: Int
    public let exit: Int32
    public let output: String
    public let failures: [Failure]

    public init(output raw: String, exit: Int32) {
        self.exit = exit
        let text = String(decoding: raw.utf8.suffix(65_536), as: UTF8.self)
            .replacing(/\u{1B}\[[0-9;]*[a-zA-Z]/, with: "")
        output = String(text.drop(while: { $0 == "\u{fffd}" }))
        var count = 0
        var failed = exit != 0
        var skipped = 0
        var failures: [Failure] = []
        var readingIssue = false
        var seen = Set<String>()
        func record(_ name: Substring, _ detail: Substring) {
            failed = true
            let title = String(name.prefix(250))
            if failures.count < 48, seen.insert(title).inserted {
                failures.append(Failure(name: title, detail: String(detail.prefix(800))))
                readingIssue = true
            }
        }
        for line in output.split(whereSeparator: \.isNewline) {
            if readingIssue, line.hasPrefix("↳"), let last = failures.last {
                if last.detail.count < 800 {
                    let detail = String((last.detail + "\n" + line).prefix(800))
                    failures[failures.count - 1] = Failure(name: last.name, detail: detail)
                }
                continue
            }
            readingIssue = false
            guard line.contains("Test ") || line.contains("Executed ") || line.contains(": error: ") else { continue }
            if line.contains("Test "), line.contains(" skipped"), line.hasPrefix("↷") {
                skipped += 1
                continue
            }
            if let run = line.firstMatch(of: #/Test run with (\d+) tests?(?: in \d+ suites?)? (passed|failed) after /#)
            {
                count = max(count, (Int(run.1) ?? 0) - skipped)
                skipped = 0
                if run.2 == "failed" { failed = true }
            } else if let run = line.firstMatch(
                of: #/Executed (\d+) tests?, with (?:(\d+) tests? skipped and )?(\d+) failures?/#)
            {
                count = max(count, (Int(run.1) ?? 0) - (run.2.flatMap { Int($0) } ?? 0))
                if run.3 != "0" { failed = true }
            } else if let issue = line.firstMatch(of: #/Test (.+?) (?:recorded an issue|failed after) /#) {
                record(issue.1.first == "\"" && issue.1.last == "\"" ? issue.1.dropFirst().dropLast() : issue.1, line)
            } else if let issue = line.firstMatch(of: #/: error: (-\[[^\]]+\]) :/#) {
                record(issue.1, line)
            } else if let issue = line.firstMatch(of: #/Test Case '(.+?)' failed /#) {
                record(issue.1, line)
            }
        }
        self.count = count
        self.failures = failures
        status = failed ? .failed : count > 0 ? .passed : .unknown
    }

    /// Only compare named tests. The same failure count can hide a regression.
    public func newFailures(since earlier: Self) -> [Failure] {
        guard earlier.status == .passed || !earlier.failures.isEmpty else { return [] }
        let known = Set(earlier.failures.map(\.name))
        return failures.filter { !known.contains($0.name) }
    }

    /// Morse reads only a count and diagnostic numbers, never arbitrary log text.
    public func readout(since baseline: Self?) -> String {
        let new = baseline.map { newFailures(since: $0) } ?? []
        var text = new.isEmpty ? headline : (new.count == 1 ? "1 new failing test" : "\(new.count) new failing tests")
        if !text.hasSuffix(".") { text += "." }
        if let pair = (new.first ?? failures.first)?.comparison,
            pair.actual.count <= 20, pair.expected.count <= 20
        {
            text += " Expected \(pair.expected), got \(pair.actual)."
        }
        return text
    }

    public var headline: String {
        switch status {
        case .passed: count == 1 ? "1 test passed" : "\(count) tests passed"
        case .failed where !failures.isEmpty: failures.count == 1 ? "1 failing test" : "\(failures.count) failing tests"
        case .failed: exit == 0 ? "Tests reported failures" : "Check failed (exit \(exit))"
        case .unknown: "Command finished. No test result found."
        }
    }
}
