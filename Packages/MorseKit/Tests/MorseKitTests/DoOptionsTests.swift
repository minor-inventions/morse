import Foundation
import Testing

@testable import MorseDo

@Suite struct DoOptionsTests {
    private func reason(_ arguments: [String]) -> String? {
        do {
            _ = try DoOptions(arguments: arguments)
            return nil
        } catch {
            return error.description
        }
    }

    @Test("Each flag reads with its value after it")
    func reads() throws {
        let options = try DoOptions(arguments: [
            "--dry-run", "--text", "open gmail", "--provider", "anthropic:claude-haiku-5-5", "--app", "Safari",
            "--turns", "3", "--log", "/tmp/steps.jsonl",
        ])
        #expect(options.dryRun && !options.noLog)
        #expect(options.task == "open gmail" && options.app == "Safari" && options.turns == 3)
        #expect(options.provider == DoOptions.ProviderChoice(kind: .anthropic, model: "claude-haiku-5-5"))
        #expect(options.log == "/tmp/steps.jsonl")
        let home = try DoOptions(arguments: ["--dry-run", "--text", "go", "--log", "~/steps.jsonl"]).log
        #expect(home == NSString(string: "~/steps.jsonl").expandingTildeInPath && home?.hasPrefix("/") == true)
        let plain = try DoOptions(arguments: ["--drive", "--text", "go", "--provider", "OpenAI", "--no-log"])
        #expect(plain.provider == DoOptions.ProviderChoice(kind: .openai) && plain.noLog && !plain.dryRun)
        #expect(plain.mode == .drive && plain.turns == DoOptions.liveTurns)
        #expect(try DoOptions(arguments: ["--dry-run", "--text", "go"]).provider == nil)
    }

    @Test("A provider that isn't one of the three, or a colon with no model, is refused, never a default")
    func providers() {
        for written in ["", "gemini", "openai:", "chatgpt: ", "chatgpt", "anthropic:\n", ":gpt-6-luna", "open ai"] {
            #expect(reason(["--text", "go", "--provider", written]) != nil, "\(written)")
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
        #expect(reason(["--text", "go", "--app"]) == "--app needs a value.")
        #expect(reason(["--text=go"]) == "There's no --text=go option.")
        #expect(reason(["--dry-run"]) == "Say what to do: --text \"open gmail\".")
        #expect(reason(["--text", "go", "--log", "/tmp/x", "--no-log"]) == "--log and --no-log don't go together.")
        #expect(reason(["--text", "go", "--log", "steps.jsonl"]) == "--log takes a full path, such as ~/steps.jsonl.")
        for turns in ["0", "21", "two", "-1"] {
            #expect(reason(["--text", "go", "--turns", turns]) == "--turns is a number from 1 to 20.", "\(turns)")
        }
    }

    @Test("One way to run: a dry run, Background with its Cua Driver, or Drive")
    func modes() throws {
        let live = try DoOptions(arguments: ["--live", "--cua", "/tmp/cua-driver", "--text", "go"])
        #expect(live.mode == .background && live.cua == "/tmp/cua-driver" && live.turns == DoOptions.liveTurns)
        #expect(try DoOptions(arguments: ["--dry-run", "--text", "go"]).turns == 1)
        #expect(try DoOptions(arguments: ["--drive", "--text", "go", "--turns", "3"]).turns == 3)
        let pick = "Pick one of --dry-run (nothing happens), --live (Background) or --drive (Drive)."
        #expect(reason(["--text", "go"]) == pick)
        #expect(reason(["--dry-run", "--drive", "--text", "go"]) == pick)
        #expect(
            reason(["--live", "--text", "go"])
                == "--live needs Cua Driver: --cua <full path>, as `just prepare-cua` leaves it.")
        #expect(reason(["--drive", "--cua", "/tmp/x", "--text", "go"]) == "--cua goes with --live.")
        #expect(reason(["--live", "--cua", "cua-driver", "--text", "go"]) == "--cua takes a full path to cua-driver.")
    }
}
