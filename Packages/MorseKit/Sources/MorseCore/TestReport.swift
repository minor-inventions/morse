import Foundation

/// Evidence from a completed, user-requested local check. A model reply, a build
/// alone, or a shell saying "OK" can never set the test status.
public struct TestReport: Sendable {
    public enum Status: Sendable { case passed, failed, unknown }

    public struct Failure: Sendable, Equatable {
        fileprivate let title: String
        fileprivate let file: String?
        public var name: String { String(title.prefix(250)) }
        public let detail: String

        fileprivate func matches(_ other: String, _ origin: String?) -> Bool {
            title == other && (file == nil || origin == nil || file == origin)
        }

        /// Only a user-requested excerpt goes back to the editable brief. XCTest
        /// often prints the full checkout path at the start of an issue.
        public func excerpt(in project: URL) -> String {
            let root = project.standardizedFileURL
            let folders = Set([root.path, root.resolvingSymlinksInPath().path])
            return folders.sorted { $0.count > $1.count }.reduce(detail) { text, folder in
                text.replacingOccurrences(of: folder + "/", with: "")
                    .replacingOccurrences(of: folder, with: "<project>")
            }
        }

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
            guard let match = detail.firstMatch(of: #/([^\s:]+\.[A-Za-z0-9]+):(\d+):/#),
                let line = Int(match.2), line > 0
            else { return nil }
            let path = String(match.1)
            let choices = files.filter { source in
                if path.hasPrefix("/") { return source.file.path == path }
                if !path.contains("/") { return source.file.lastPathComponent == path }
                // Swift Testing often prints a module and filename instead of a project-relative path.
                return source.path == path || source.path.hasSuffix("/" + path)
            }
            guard choices.count == 1, let file = choices.first else { return nil }
            return (file, line)
        }
    }

    public let status: Status
    public let count: Int
    public let exit: Int32
    public let output: String
    public let failures: [Failure]

    private let passes: Set<String>
    private let incomplete: Bool

    public init(output: String, exit: Int32) {
        var stream = Output()
        stream.append(Data(output.utf8))
        self = stream.finish(exit: exit)
    }

    /// Read evidence while the test runs. A verbose command can push a failure or
    /// a skipped test out of the visible tail long before the summary arrives.
    package struct Output: Sendable {
        private var tail = Data()
        private var pending = Data()
        private var discarding = false
        private var swiftCount = 0
        private var xctestCount = 0
        fileprivate var count: Int { swiftCount + xctestCount }
        fileprivate var failed = false
        fileprivate var failures: [Failure] = []
        fileprivate var passes = Set<String>()
        fileprivate var incomplete = false
        private var skipped = 0
        fileprivate var skippedTitles = Set<String>()
        private var readingIssue = false

        package init() {}

        package mutating func append(_ bytes: Data) {
            tail.append(bytes.suffix(65_536))
            if tail.count > 65_536 { tail.removeFirst(tail.count - 65_536) }
            var first = bytes.startIndex
            while first < bytes.endIndex {
                let end = bytes[first...].firstIndex(of: 10) ?? bytes.endIndex
                if !discarding, pending.count + (end - first) <= 65_536 {
                    pending.append(bytes[first..<end])
                } else {
                    discarding = true
                    incomplete = true
                }
                guard end < bytes.endIndex else { break }
                if !discarding { parseLine() }
                pending.removeAll(keepingCapacity: true)
                discarding = false
                first = end + 1
            }
        }

        private mutating func parseLine() {
            var line = String(decoding: pending, as: UTF8.self)
            guard readingIssue || line.contains("Test ") || line.contains("Executed ") || line.contains(": error: ")
            else { return }
            if line.contains("\u{1B}") { line = line.replacing(/\u{1B}\[[0-9;]*[a-zA-Z]/, with: "") }
            line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            // Xcode uses a private-use glyph in place of Swift Testing's ↳.
            if readingIssue, line.hasPrefix("↳") || line.hasPrefix("\u{100135}"), let last = failures.last {
                if last.detail.count < 800 {
                    let detail = String((last.detail + "\n↳" + line.dropFirst()).prefix(800))
                    failures[failures.count - 1] = Failure(title: last.title, file: last.file, detail: detail)
                }
                return
            }
            readingIssue = false
            if let run = line.firstMatch(of: #/Test run with (\d+) tests?(?: in \d+ suites?)? (passed|failed) after /#)
            {
                swiftCount = max(swiftCount, (Int32(run.1).map(Int.init) ?? 0) - skipped)
                skipped = 0
                if run.2 == "failed" { failed = true }
            } else if let run = line.firstMatch(
                of: #/Executed (\d+) tests?, with (?:(\d+) tests? skipped and )?(\d+) failures?/#)
            {
                xctestCount = max(xctestCount, (Int32(run.1).map(Int.init) ?? 0) - (run.2.flatMap { Int($0) } ?? 0))
                if run.3 != "0" { failed = true }
            } else if let skip = line.firstMatch(of: #/Test (.+) skipped(?:\.|:| \()/#) {
                skipped += 1
                if skippedTitles.count < 16_384 { skippedTitles.insert(name(skip.1)) } else { incomplete = true }
            } else if let issue = line.firstMatch(of: #/Test (.+?) (?:recorded an issue|failed after) /#) {
                record(name(issue.1), line)
            } else if let issue = line.firstMatch(of: #/: error: (-\[[^\]]+\]) :/#) {
                record(name(issue.1), line)
            } else if let issue = line.firstMatch(of: #/Test Case '(.+?)' failed /#) {
                record(name(issue.1), line)
            } else if let ok = line.firstMatch(of: #/Test (.+?) passed after /#) {
                if passes.count < 16_384 { passes.insert(name(ok.1)) }
            } else if let ok = line.firstMatch(of: #/Test Case '(.+?)' passed /#) {
                if passes.count < 16_384 { passes.insert(name(ok.1)) }
            }
        }

        private mutating func name(_ raw: Substring) -> String {
            let unquoted = raw.first == "\"" && raw.last == "\"" ? raw.dropFirst().dropLast() : raw
            guard unquoted.utf8.count <= 1024 else {
                incomplete = true
                return String(unquoted.prefix(250))
            }
            return String(unquoted)
        }

        private mutating func record(_ title: String, _ line: String) {
            failed = true
            // Swift prints the source on the issue and repeats only the title on
            // the summary. Distinct suites can use the same display title.
            let file = line.firstMatch(of: #/recorded an issue at (.+?):\d+:/#).map { String($0.1) }
            guard !failures.contains(where: { $0.matches(title, file) }) else { return }
            guard failures.count < 48 else { return incomplete = true }
            failures.append(Failure(title: title, file: file, detail: String(line.prefix(800))))
            readingIssue = true
        }

        package mutating func finish(exit: Int32) -> TestReport {
            if !pending.isEmpty && !discarding { parseLine() }
            let text = String(decoding: tail, as: UTF8.self)
                .replacing(/\u{1B}\[[0-9;]*[a-zA-Z]/, with: "")
            return TestReport(self, text: String(text.drop(while: { $0 == "\u{fffd}" })), exit: exit)
        }
    }

    private init(_ stream: Output, text: String, exit: Int32) {
        self.exit = exit
        output = text
        count = stream.count
        failures = stream.failures
        passes = stream.passes.subtracting(stream.skippedTitles)
        incomplete = stream.incomplete
        status = exit != 0 || stream.failed ? .failed : count > 0 && !incomplete ? .passed : .unknown
    }

    /// Only compare named tests. The same failure count can hide a regression.
    public func newFailures(since earlier: Self) -> [Failure] {
        guard !incomplete, !earlier.incomplete, earlier.status == .passed || !earlier.failures.isEmpty else {
            return []
        }
        return failures.filter { failure in
            !earlier.failures.contains { $0.matches(failure.title, failure.file) }
        }
    }

    /// A missing diagnostic alone tells us nothing. Look for an explicit pass.
    public func recovered(since earlier: Self) -> [String] {
        guard !incomplete, !earlier.incomplete else { return [] }
        // A pass without a source file cannot identify which same-named test recovered.
        let passing = passes.subtracting(earlier.passes).subtracting(failures.map(\.title))
        let counts = Dictionary(grouping: earlier.failures, by: \.title)
        return earlier.failures.filter { passing.contains($0.title) && counts[$0.title]?.count == 1 }.map(\.name)
    }

    /// Name every passing case only for a small run with a complete list.
    public var passingTests: [String] {
        guard status == .passed, count <= 6, count == passes.count else { return [] }
        return passes.sorted().map { String($0.prefix(250)) }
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
        case .failed where incomplete: "Tests failed. Some output was too long to compare."
        case .failed where !failures.isEmpty: failures.count == 1 ? "1 failing test" : "\(failures.count) failing tests"
        case .failed: exit == 0 ? "Tests reported failures" : "Check failed (exit \(exit))"
        case .unknown: "Command finished. No test result found."
        }
    }
}
