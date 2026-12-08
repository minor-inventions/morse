import Foundation
import RegexBuilder
import Testing

/// What you said never goes to the unified log, a crash report or a trace
/// (docs/adr/0013-local-history.md). This reads every Swift file in the app and MorseKit,
/// finds each logging call (Logger, print, NSLog, os_signpost), and fails if any of its
/// interpolations names something that holds dictated text.
@Suite("No dictated text in logs")
struct NoTextInLogsTests {
    /// Names that hold what the user said, in the app and MorseKit.
    static let textNames: Set<String> = [
        "text", "texts", "transcript", "said", "heard", "written", "preview", "raw", "cleaned",
        "entry", "entries", "recent", "history", "lastText", "tried", "words", "output",
    ]

    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    static func swiftFiles() -> [URL] {
        ["App", "Packages/MorseKit/Sources"].flatMap { folder -> [URL] in
            let base = root.appendingPathComponent(folder)
            let found = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)
            return (found?.allObjects as? [URL] ?? []).filter {
                // The eval tools print scripted test prompts to the terminal on purpose:
                // `say` speaks them, nobody dictates them.
                $0.pathExtension == "swift" && !$0.path.contains("/morse-eval/") && !$0.path.contains("/morse-record/")
            }
        }
    }

    /// The text from `start` (just past an opening bracket) to its matching close.
    static func balanced(_ chars: [Character], from start: Int) -> (String, Int) {
        var depth = 1
        var index = start
        while index < chars.count, depth > 0 {
            if chars[index] == "(" { depth += 1 }
            if chars[index] == ")" { depth -= 1 }
            index += 1
        }
        return (String(chars[start..<max(start, index - 1)]), index)
    }

    /// Each logging call's interpolations in `source`.
    static func loggedExpressions(in source: String) -> [String] {
        let logger =
            /\b(log|logger|Log\.make\([^)]*\))\s*\.\s*(debug|info|notice|error|warning|fault|trace|critical|log)/
        let call = Regex {
            ChoiceOf {
                logger
                /\b(print|NSLog|os_signpost|os_log)/
            }
            /\s*\(/
        }
        let chars = Array(source)
        var found: [String] = []
        for match in source.matches(of: call) {
            let start = source.distance(from: source.startIndex, to: match.range.upperBound)
            let (body, _) = balanced(chars, from: start)
            let inner = Array(body)
            var index = 0
            while index < inner.count - 1 {
                if inner[index] == "\\", inner[index + 1] == "(" {
                    let (expression, end) = balanced(inner, from: index + 2)
                    found.append(expression)
                    index = end
                } else {
                    index += 1
                }
            }
        }
        return found
    }

    static func identifiers(_ expression: String) -> Set<String> {
        Set(expression.matches(of: /[A-Za-z_][A-Za-z0-9_]*/).map { String($0.output) })
    }

    @Test("The scan finds the app's and MorseKit's Swift files")
    func seesFiles() {
        #expect(Self.swiftFiles().count > 30)
    }

    @Test("The scan would catch a transcript in a log line")
    func catches() {
        let bad = #"log.info("pasted \(text, privacy: .public) into \(app)")"#
        let names = Self.loggedExpressions(in: bad).flatMap(Self.identifiers)
        #expect(names.contains("text"))
        let fine = #"log.info("\(seconds, format: .fixed(precision: 1))s; \(self.trace.summary, privacy: .public)")"#
        #expect(Self.loggedExpressions(in: fine).flatMap(Self.identifiers).allSatisfy { !Self.textNames.contains($0) })
    }

    @Test("No logging call names dictated text")
    func noneLogged() throws {
        for file in Self.swiftFiles() {
            let source = try String(contentsOf: file, encoding: .utf8)
            for expression in Self.loggedExpressions(in: source) {
                // A count or a yes/no says nothing about what was said.
                let trimmed = expression.split(separator: ",").first.map(String.init) ?? expression
                if trimmed.hasSuffix(".count") || trimmed.hasSuffix(".isEmpty") { continue }
                let hit = Self.identifiers(expression).intersection(Self.textNames)
                #expect(hit.isEmpty, "\(file.lastPathComponent) logs \\(\(expression))")
            }
        }
    }
}
