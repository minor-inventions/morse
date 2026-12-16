import Foundation
import Testing

@testable import MorseDo

#if canImport(AppKit)
    import MorseContext
#endif

@Suite struct DoOptionsTests {
    private func reason(_ arguments: [String]) -> String? {
        do {
            _ = try DoOptions(arguments: arguments)
            return nil
        } catch {
            return error.description
        }
    }

    @Test("Flags read as written, with a space or an equals sign")
    func reads() throws {
        let options = try DoOptions(arguments: [
            "--dry-run", "--text", "open gmail", "--provider=anthropic:claude-haiku-5-5", "--app", "Safari",
            "--turns=3", "--log", "/tmp/steps.jsonl",
        ])
        #expect(options.dryRun && !options.noLog)
        #expect(options.task == "open gmail" && options.app == "Safari" && options.turns == 3)
        #expect(options.provider == DoOptions.ProviderChoice(kind: .anthropic, model: "claude-haiku-5-5"))
        #expect(options.log == "/tmp/steps.jsonl")
        let plain = try DoOptions(arguments: ["--text=go", "--provider", "OpenAI", "--no-log"])
        #expect(plain.provider == DoOptions.ProviderChoice(kind: .openai) && plain.noLog && !plain.dryRun)
        #expect(try DoOptions(arguments: ["--text", "go"]).provider == nil)
    }

    @Test("A provider that isn't one of the three, or a colon with no model, is refused, never a default")
    func providers() {
        for written in ["", "gemini", "openai:", "chatgpt: ", ":gpt-6-luna", "open ai"] {
            #expect(reason(["--text", "go", "--provider=\(written)"]) != nil, "\(written)")
        }
        #expect(
            reason(["--text", "go", "--provider", "openai:"])
                == "Name the model after the colon: --provider openai:<model>.")
    }

    @Test("Unknown flags, stray words, repeats and missing values are refused")
    func refusals() {
        #expect(reason(["--text", "go", "--dryrun"]) == "There's no --dryrun option.")
        #expect(reason(["--text", "go", "-v"]) == "There's no -v option.")
        #expect(reason(["open", "gmail"]) == "Unexpected \"open\": put the task in --text.")
        #expect(reason(["--text", "a", "--text", "b"]) == "--text is given twice.")
        #expect(reason(["--text"]) == "--text needs a value.")
        #expect(reason(["--text", "--dry-run"]) == "--text needs a value.")
        #expect(reason(["--text", "  "]) == "--text needs a value.")
        #expect(reason(["--text", "go", "--app="]) == "--app needs a value.")
        #expect(reason(["--text", "go", "--dry-run=yes"]) == "--dry-run takes no value.")
        #expect(reason(["--dry-run"]) == "Say what to do: --text \"open gmail\".")
        #expect(reason(["--text", "go", "--log", "x", "--no-log"]) == "--log and --no-log don't go together.")
        for turns in ["0", "21", "two", "-1"] {
            #expect(reason(["--text", "go", "--turns", turns]) == "--turns is a number from 1 to 20.", "\(turns)")
        }
    }
}

@Suite struct AgentEdgeTests {
    private func reason(_ line: String) -> String? {
        do {
            _ = try AgentCommand.parse(line)
            return nil
        } catch {
            return error.reason
        }
    }

    @Test("A click takes one button and one count; counts and #N are plain digits")
    func strictNumbers() throws {
        let click = "click takes one button (left, right, middle) and one count (x1 to x3)"
        #expect(reason("click 1 1 left right") == click)
        #expect(reason("click 1 1 x2 x3") == click)
        #expect(reason("click 1 1 x+2") == click)
        #expect(reason("focus #+1") != nil)
        #expect(reason("type #１ \"a\"") != nil)
        #expect(try AgentCommand.parse("click 1 1 x2 right") == .click(PixelPoint(1, 1), button: .right, count: 2))
    }

    @Test("+ is the = key, alone or held with modifiers")
    func plus() throws {
        #expect(try AgentCommand.parse("press +") == .press(KeyChord([], "=")))
        #expect(try AgentCommand.parse("press cmd++") == .press(KeyChord([.command], "=")))
    }

    @Test("An address or app name is one line")
    func oneLine() {
        #expect(reason("open \"https://mail.google.com\nrm -rf\"") == "open takes one line")
        #expect(reason("open \"Notes\u{7}\"") == "open takes one line")
    }

    @Test("The dry run refuses a key it has no code for rather than pressing another")
    func unknownKey() async {
        await #expect(throws: StepRefusal("there's no key named hyper")) {
            try await DryRunExecutor().perform(.press(KeyChord([], "hyper")), on: AgentFixtures.observation)
        }
    }

    @Test("Working in an app that isn't in front, the planner learns where keys and typing go")
    func background() {
        var observation = AgentFixtures.observation
        observation.front = "Terminal"
        let text = PlannerPrompt.turn(task: "go", observation: observation, steps: [])
        #expect(
            text.contains(
                "Working in: Safari, which is not in front (Terminal is): keys, shortcuts and typing without #N go to "
                    + "Terminal. Use #N for Safari's controls; some may be hidden behind Terminal."))
    }

    @Test("Past its size the log keeps its newer half, and an old file is made owner-only again")
    func logLimits() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("steps.jsonl")
        let old = StepTiming(
            run: UUID(), date: Date(timeIntervalSince1970: 0), provider: "P", model: "m", live: false, turn: 1,
            step: .observe, at: 1)
        let line = String(decoding: try StepLog.encoder.encode(old), as: UTF8.self) + "\n"
        let lines = StepLog.largest / line.utf8.count + 2
        try String(repeating: line, count: lines).write(to: url, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)

        let log = StepLog(url: url)
        var new = old
        new.at = 2
        try log.add(new)
        let size = try #require(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
        #expect(size <= StepLog.largest / 2 + line.utf8.count)
        let kept = log.load()
        #expect(kept.count == size / line.utf8.count && kept.last == new)
        #expect(kept.dropLast().allSatisfy { $0 == old })
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    #if canImport(AppKit)
        @Test("The privacy check fails closed: with no app in front, secure input alone stops the look")
        func privacy() {
            #expect(MacObserver.isPrivate(nil, secret: { _ in true }, passwordField: { _ in false }))
            #expect(!MacObserver.isPrivate(nil, secret: { _ in false }, passwordField: { _ in false }))
            let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 7)
            #expect(MacObserver.isPrivate(safari, secret: { _ in false }, passwordField: { $0 == 7 }))
            #expect(!MacObserver.isPrivate(safari, secret: { _ in false }, passwordField: { _ in false }))
            let manager = FrontApp(name: "Passwords", bundleID: "com.apple.Passwords", pid: 8)
            #expect(MacObserver.isPrivate(manager, secret: { _ in false }, passwordField: { _ in false }))
        }
    #endif
}
