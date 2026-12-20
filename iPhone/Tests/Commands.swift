import Foundation

@main
struct Commands {
    static func checkVoice() {
        var turn = SpeechTurn()
        func quiet(_ frames: Int) -> SpeechTurn.Event {
            var event = SpeechTurn.Event.wait
            for _ in 0..<frames {
                event = turn.audio(rms: 0.0005, seconds: 0.025)
                if event != .wait { break }
            }
            return event
        }
        precondition(quiet(100) == .wait)
        precondition(turn.transcription("Open", final: false, failed: false) == .wait)
        precondition(quiet(35) == .wait)
        precondition(turn.audio(rms: 0.1, seconds: 0.025) == .wait)
        precondition(quiet(35) == .wait)
        precondition(turn.transcription("Open Notes", final: false, failed: false) == .wait)
        precondition(quiet(28) == .wait)
        precondition(turn.transcription("Open Notes", final: false, failed: false) == .wait)
        precondition(quiet(18) == .finish)
        precondition(turn.finish() == .wait)
        precondition(turn.transcription("Open Maps", final: true, failed: false) == .submit("Open Maps"))
        precondition(turn.transcription("Open Maps", final: true, failed: false) == .wait)
        precondition(quiet(60) == .wait)

        var failed = SpeechTurn()
        precondition(failed.transcription("Open Calendar", final: false, failed: false) == .wait)
        precondition(failed.finish() == .finish)
        precondition(failed.transcription(nil, final: false, failed: true) == .discard)
        precondition(failed.transcription("Open Calendar", final: true, failed: false) == .wait)
        var empty = SpeechTurn()
        precondition(empty.transcription("  ", final: true, failed: false) == .discard)
        var immediate = SpeechTurn()
        precondition(immediate.transcription("47 times 83", final: true, failed: false) == .submit("47 times 83"))
    }

    static func checkMeter() throws {
        var meter = VoiceMeter()
        precondition(meter.sample(rms: .nan, seconds: 0.1) == nil)
        precondition(meter.sample(rms: 1, seconds: .infinity) == nil)
        precondition(meter.sample(rms: 1, seconds: 0) == nil)
        // A brief peak survives quieter buffers in the same window.
        precondition(meter.sample(rms: 1, seconds: 0.025) == nil)
        precondition(meter.sample(rms: 0, seconds: 0.025) == nil)
        precondition(meter.sample(rms: 0, seconds: 0.025) == nil)
        let loud = meter.sample(rms: 0, seconds: 0.025)!
        precondition(loud.levels == VoiceLevels(last: 10) && !loud.publish)
        let spoken = meter.sample(rms: 0.02, seconds: 0.1)!
        precondition(spoken.levels == VoiceLevels(middle: 10, last: 5) && !spoken.publish)
        let quiet = meter.sample(rms: 0.0003, seconds: 0.1)!
        precondition(quiet.levels == VoiceLevels(first: 10, middle: 5) && quiet.publish)
        for window in 1...6 {
            let reading = meter.sample(rms: 0, seconds: 0.1)!
            if window >= 2 { precondition(reading.levels == VoiceLevels()) }
            precondition(reading.publish == (window == 3))
        }
        let encoded = try JSONEncoder().encode(quiet.levels)
        let values = try JSONDecoder().decode([String: Int].self, from: encoded)
        precondition(values == ["first": 10, "middle": 5, "last": 0])
    }

    @MainActor static func checkPointTaps() async throws {
        let window = PhoneNode(type: 2, width: 400, height: 800)
        let disabled = PhoneNode(type: 9, label: "Play", y: 100, enabled: false)
        let other = PhoneNode(type: 2, label: "Photos", identifier: "other.app", width: 400, height: 800)
        let changed = [window, PhoneNode(type: 9, label: "Delete", y: 100)]
        for after in [[window, disabled], changed, [other]] {
            let phone = PretendPhone()
            let moved = after.last != disabled
            phone.screens["home"] = moved ? [window] : after
            var turns = 0
            let run = PhoneRun(hands: phone) { turn, _ in
                turns += 1
                switch turns {
                case 1: return "open \"Photos\""
                case 2:
                    phone.screens["home"] = after
                    return "tap at 5 105 \"Play\""
                default:
                    precondition(turn.contains(moved ? "was gone" : "turned off"), turn)
                    return "done"
                }
            }
            _ = try await run.run("Play")
            precondition(turns == 3 && phone.log == ["open Photos"])
        }
    }

    static func main() async throws {
        try await checkPointTaps()
        let mail = PretendPhone()
        mail.screens["home"] = [PhoneNode(type: 75, label: "Draft")]
        mail.allow = false
        var steps = ["open \"Mail\"", "swipe left #1", "done"]
        let run = PhoneRun(hands: mail) { _, _ in steps.removeFirst() }
        let outcome = try await run.run("Read mail")
        precondition(outcome == .review("Stopped before swiping.") && mail.log.count == 2)
        let personal = UUID(), work = UUID()
        let entries = [
            Exchange(request: "private", accountID: personal), Exchange(request: "signed out"),
            Exchange(request: "work", accountID: work), Exchange(request: "old", accountID: work, date: .distantPast),
        ]
        let saved = try JSONEncoder().encode(entries)
        let history = try JSONDecoder().decode([Exchange].self, from: saved)
        precondition(history.filter { $0.canShare(with: work) }.map(\.request) == ["work"])
        precondition(!history.contains { $0.canShare(with: nil) })
        try checkMeter()
        checkVoice()
        let sample = Calculation(left: 47, operation: .multiply, right: 83)
        precondition(sample.keys == ["4", "7", "×", "8", "3", "="])
        precondition(sample.result == 3901)
        precondition(Command("Open Calculator and calculate 47 times 83.") == .calculate(sample, inCalculator: true))
        let square = Calculation(left: 2, operation: .multiply, right: 2)
        precondition(Command("Open Calculator and do 2x2") == .calculate(square, inCalculator: true))
        precondition(square.keys == ["2", "×", "2", "="] && square.result == 4)
        precondition(Command("Open Calculator and do 2x2 then tap Send") == nil)
        precondition(Command("Open Calculator, and calculate 47 times 83") == .calculate(sample, inCalculator: true))
        for text in ["What’s 47 times 83?", "What is 47 × 83?", "47x83", "Calculate 47 multiplied by 83"] {
            precondition(Command(text) == .calculate(sample, inCalculator: false))
        }
        precondition(
            Command("3 minus 5") == .calculate(.init(left: 3, operation: .subtract, right: 5), inCalculator: false))
        precondition(Command("0+1") == .calculate(.init(left: 0, operation: .add, right: 1), inCalculator: false))
        precondition(PhoneApp.named("Notes")?.launchURL?.absoluteString == "mobilenotes://")
        precondition(PhoneApp.named("Calculator")?.launchURL == nil)
        precondition(Set(PhoneApp.all.map(\.bundleID)).count == PhoneApp.all.count)
        for app in PhoneApp.all { precondition(Command("Open \(app.name)") == .open(app)) }
        for text in [
            "", "don't open Notes", "open", "Open Calculator and", "47", "5-1 then send", "1.2+7",
            "00000+8", "12345678909876543210 * 80", "Open Wallet", "Open Notes and delete all",
        ] {
            precondition(Command(text) == nil)
        }
        checkScreen()
        checkSteps()
        try await checkRun()
        try await checkCalculator()
        let body = PhonePrompt.body(turn: "hello", model: "test-model")
        precondition(Set(body.keys) == ["input", "instructions", "store", "stream", "model"])
        precondition(body["store"] as? Bool == false && body["stream"] as? Bool == true)
        precondition(body["model"] as? String == "test-model")
        let quick = PhonePrompt.body(turn: "hello", model: "test-model", quick: true)["reasoning"] as? [String: String]
        precondition(quick == ["effort": "low"])
        precondition(
            PhonePrompt.turn(task: "x", now: "Friday", screen: nil, steps: [], unchanged: false).hasPrefix(
                "Now: Friday\n\nTask: x"))
        let input = body["input"] as? [[String: Any]]
        precondition(input?.count == 1 && input?.first?["role"] as? String == "user")
        let parts = input?.first?["content"] as? [[String: String]]
        precondition(parts == [["type": "input_text", "text": "hello"]])
        let seen =
            PhonePrompt.body(turn: "hello", picture: Data([1, 2, 3]), model: "test-model")["input"] as? [[String: Any]]
        precondition(
            seen?.first?["content"] as? [[String: String]] == [
                ["type": "input_text", "text": "hello"],
                ["type": "input_image", "image_url": "data:image/jpeg;base64,AQID"],
            ])
        let catalog = """
            {"models":[{"slug":"hidden","visibility":"hide"},{"slug":"unknown"},{"slug":"","visibility":"list"},
            {"slug":"preferred","display_name":"Preferred","visibility":"list"},{"slug":"second","visibility":"list"},
            {"slug":"preferred","visibility":"list"}]}
            """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let visible = try decoder.decode(PlanCatalog.self, from: Data(catalog.utf8)).visible
        precondition(visible.map(\.slug) == ["preferred", "second"] && visible.first?.displayName == "Preferred")
        print("Voice, sound meter, command, screen, step, run, ChatGPT request and model list checks passed")
    }
}
