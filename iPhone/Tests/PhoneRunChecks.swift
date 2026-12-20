import Foundation

/// A pretend phone. Each tap can move it to another screen.
@MainActor final class PretendPhone: PhoneHands {
    var screens: [String: [PhoneNode]] = [:]
    var current = "home"
    var moves: [String: String] = [:]
    var gone: Set<String> = []
    var hidden: Set<String> = []
    var allow = true
    var log: [String] = []
    var onTap: ((String) -> Void)?

    /// What the user says when asked.
    var answers: [String?] = []
    var missing: Set<String> = []
    var late: Set<String> = []

    func open(_ name: String) throws {
        log.append("open \(name)")
        if missing.contains(name) { throw PhoneFailure.missing }
        if late.contains(name) { throw PhoneFailure.refused("it didn’t open in time") }
    }
    /// How many more looks until the last tap shows.
    var slow = 0
    private var next: String?
    func look() -> [PhoneNode] {
        if let next {
            slow -= 1
            if slow <= 0 { (current, self.next) = (next, nil) }
        }
        return screens[current] ?? []
    }
    var drawn = ""
    func picture() -> Data? { Data("picture of \(current)\(drawn)".utf8) }
    func tap(x: Int, y: Int) {
        log.append("tap \(x),\(y)")
        onTap?("")
    }
    func tap(_ item: PhoneScreen.Item) throws {
        if gone.contains(item.label) { throw PhoneFailure.missing }
        if hidden.contains(item.label) { throw PhoneFailure.hidden }
        log.append("tap \(item.label)")
        onTap?(item.label)
        guard let to = moves[item.label] else { return }
        if slow > 0 { next = to } else { current = to }
    }
    func hold(_ item: PhoneScreen.Item) { log.append("hold \(item.label)") }
    func swipe(_ item: PhoneScreen.Item, left: Bool) { log.append("swipe \(left ? "left" : "right") \(item.label)") }
    func set(_ item: PhoneScreen.Item, to value: String) { log.append("set \(item.kind) to \(value)") }
    func type(_ text: String, into item: PhoneScreen.Item, replacing: Bool) {
        log.append("\(replacing ? "replace" : "type") \(text) in \(item.label)")
    }
    func ask(_ question: String) -> String? {
        log.append("ask \(question)")
        return answers.removeFirst()
    }
    func enter(in item: PhoneScreen.Item) { log.append("enter") }
    func scroll(down: Bool) { log.append(down ? "down" : "up") }
    func confirm(_ question: String) -> Bool {
        log.append("confirm \(question)")
        return allow
    }
    func pause(_ milliseconds: Int) {}
}

extension Commands {
    static func checkScreen() {
        let window = PhoneNode(type: 2, width: 400, height: 800)
        let screen = PhoneScreen(
            app: "Test",
            nodes: [
                window,
                PhoneNode(type: 20, label: "2", y: 10, parent: 0),
                PhoneNode(type: 48, label: "Edit field", value: "4", y: 30, parent: 0),
                // A row with no label of its own takes its text. The text isn't repeated.
                PhoneNode(type: 75, y: 60, width: 400, height: 40, parent: 0),
                PhoneNode(type: 48, label: "Milk", y: 60, parent: 3),
                PhoneNode(type: 48, label: "Today", y: 80, parent: 3),
                PhoneNode(type: 50, label: "Password", value: "hunter2", y: 120, parent: 0),
                PhoneNode(type: 9, label: "Far away", y: 900, parent: 0),
                PhoneNode(type: 9, label: "Say \"hi\"\nnow", y: 150, enabled: false, parent: 0),
                PhoneNode(type: 49, hint: "Title", y: 170, focused: true, parent: 0),
                PhoneNode(type: 19, y: 600, width: 400, height: 200, parent: 0),
                PhoneNode(type: 20, label: "q", y: 650, parent: 10),
                PhoneNode(type: 1, label: "Custom control", y: 200, parent: 0),
                PhoneNode(type: 9, y: 220, parent: 0),
            ])
        precondition(
            screen.list == """
                #1 key "2"
                #2 text "Edit field" = "4"
                #3 row "Milk, Today"
                #4 password field "Password"
                #5 button "Say 'hi' now" (off)
                #6 field "Title" (focused)
                #7 item "Custom control"
                #8 button
                """)
        precondition(!PhonePrompt.turn(task: "x", screen: screen, steps: [], unchanged: false).contains("hunter2"))
        // As Contacts describes a Notes field it hasn't drawn yet.
        let undrawn = PhoneScreen(
            app: "Contacts",
            nodes: [
                window, PhoneNode(type: 75, label: "Notes", y: 1373, width: 370, height: 106, parent: 0),
                PhoneNode(type: 52, label: "Notes", y: 132, width: 330, height: 22, parent: 1),
                PhoneNode(type: 49, hint: "Company", y: 512, width: 330, height: 22, parent: 0),
            ])
        precondition(undrawn.list == "#1 field \"Company\"", undrawn.list)
        // As Settings describes one row with a switch and one that opens another screen.
        let settings = PhoneScreen(
            app: "Settings",
            nodes: [
                window,
                PhoneNode(type: 75, label: "Bold Text", y: 10, parent: 0),
                PhoneNode(type: 40, label: "Bold Text", value: "0", y: 10, parent: 1),
                PhoneNode(type: 9, label: "Bold Text", y: 10, parent: 2),
                PhoneNode(type: 40, value: "0", y: 10, parent: 2),
                PhoneNode(type: 75, label: "Larger Text, Off", y: 50, parent: 0),
                PhoneNode(type: 9, label: "Larger Text, Off", y: 50, parent: 5),
                PhoneNode(type: 9, label: "chevron", y: 50, enabled: false, parent: 5),
            ])
        precondition(settings.list == "#1 switch \"Bold Text\" = \"0\"\n#2 button \"Larger Text, Off\"", settings.list)
        let many = PhoneScreen(
            app: "Test", nodes: [window] + (1...150).map { PhoneNode(type: 9, label: "B\($0)", y: 10, parent: 0) })
        precondition(many.items.count == 120 && many.list.hasSuffix("… and 30 more"))
        precondition(many.item(0) == nil && many.item(121) == nil && many.item(120)?.label == "B120")
        precondition(PhoneScreen(app: "Test", nodes: []).list == "Nothing readable.")
    }

    static func checkSteps() {
        let good: [(String, PhoneStep)] = [
            ("open \"Notes\"", .open("Notes")), ("tap #12", .tap(12)), ("click #3", .tap(3)),
            ("tap at 120 44 \"Play\"", .tapAt(120, 44, "Play")),
            ("press return", .enter), ("type #4 \"a \\\"b\\\"\\nc\"", .type(4, "a \"b\"\nc")),
            ("type \"milk\"", .type(nil, "milk")), ("scroll down", .scroll(down: true)), ("wait 300", .wait(300)),
            ("ask \"Which one?\"", .ask("Which one?")), ("done \"It’s 4.\"", .done("It’s 4.")),
            ("note \"a\"", .note("a")), ("hold #2", .hold(2)), ("swipe left #3", .swipe(left: true, 3)),
            ("replace #4 \"a\"", .replace(4, "a")),
            ("set #5 \"30\"", .set(5, "30")),
        ]
        for (line, step) in good { precondition((try? PhoneStep(line)) == step, line) }
        for line in [
            "", "tap 12", "tap at 12 13", "tap at x 13 \"a\"", "tap by 1 2 \"a\"", "tap \"#12\"", "tap #12 #13",
            "tap #0", "tap #-1", "tap #+3", "tap #-9223372036854775808", "tap #x", "type milk", "type #4 \"milk",
            "scroll left",
            "hold 2", "swipe up #2", "swipe left", "replace \"a\"", "set #5 30", "wait 90000", "wait -1", "delete #4",
            "press #", "open", "Sure! tap #4", "done yes",
        ] {
            precondition((try? PhoneStep(line)) == nil, line)
        }
    }

    @MainActor static func checkRun() async throws {
        func button(_ label: String, _ type: Int = 9, _ y: Double = 10, focused: Bool = false) -> PhoneNode {
            PhoneNode(type: type, label: label, y: y, focused: focused)
        }
        func go(
            _ phone: PretendPhone, _ replies: [String], turns: Int = 15, earlier: [String] = []
        ) async throws -> (PhoneRun.Outcome, [String]) {
            var left = replies
            var sent: [String] = []
            let run = PhoneRun(
                hands: phone,
                plan: { turn, picture in
                    sent.append(turn + (picture.map { "\n" + String(decoding: $0, as: UTF8.self) } ?? ""))
                    return left.count > 1 ? left.removeFirst() : left[0]
                }, earlier: earlier, turns: turns)
            return (try await run.run("task"), sent)
        }
        func phone(_ nodes: [PhoneNode]) -> PretendPhone {
            let phone = PretendPhone()
            phone.screens["home"] = nodes
            return phone
        }

        // A question touches nothing, in either form of reply.
        for reply in ["done \"Blue light scatters.\"", "Blue light scatters."] {
            let idle = phone([])
            let (outcome, _) = try await go(idle, [reply])
            precondition(outcome == .done("Blue light scatters.") && idle.log.isEmpty)
        }

        // Look, act, look again. A "done" written before looking is not believed.
        let settings = phone([button("Sound"), button("Display")])
        settings.screens["sound"] = [button("Volume", 48), button("Loud")]
        settings.moves = ["Sound": "sound"]
        let (found, sent) = try await go(
            settings, ["open \"Settings\"\ntap #1", "tap #1\ndone \"Changed it.\"", "done \"Sound is open.\""])
        precondition(found == .done("Sound is open.") && settings.log == ["open Settings", "tap Sound"])
        precondition(sent.count == 3 && sent[0].contains("Nothing is open yet."))
        precondition(sent[1].contains("#1 button \"Sound\"") && sent[2].contains("#1 text \"Volume\""))
        precondition(sent[2].contains("- tapped “Sound”"))

        // A screen that's slow to open isn't mistaken for a tap that did nothing.
        settings.current = "home"
        settings.slow = 4
        let (_, late) = try await go(settings, ["open \"Settings\"", "tap #1", "done"])
        precondition(late[2].contains("#2 button \"Loud\"") && !late[2].contains("didn't change"))

        // Anything that sends, deletes, buys or has no name asks first. No ends the run.
        for (node, name) in [(button("Send"), "“Send”"), (button(""), "an unlabelled button")] {
            let risky = phone([node])
            risky.allow = false
            let (stopped, _) = try await go(risky, ["open \"Messages\"", "tap #1"])
            precondition(stopped == .review("Stopped before tapping \(name)."))
            precondition(risky.log == ["open Messages", "confirm Tap \(name) in Messages?"])
        }
        let yes = phone([button("Send")])
        _ = try await go(yes, ["open \"Messages\"", "tap #1", "done \"Sent.\""])
        precondition(yes.log == ["open Messages", "confirm Tap “Send” in Messages?", "tap Send"])

        // Pages about a sensitive subject are fine to open. Acting on one still asks.
        for (label, asks) in [
            ("Privacy & Security", false), ("AutoFill & Passwords", false), ("Account", false),
            ("Delete Account", true),
            ("Reset Password", true), ("Sign Out", true), ("Pay", true), ("Share", true),
        ] {
            let page = phone([button(label)])
            _ = try await go(page, ["open \"Settings\"", "tap #1", "done"])
            precondition(page.log.contains { $0.hasPrefix("confirm") } == asks, label)
        }

        // A spot in the picture works where the list has nothing, one tap per look.
        let window = PhoneNode(type: 2, width: 400, height: 800)
        let game = phone([window])
        let (_, views) = try await go(
            game, ["open \"Photos\"", "tap at 200 300 \"Play\"\ntap at 10 10 \"Back\"", "tap at 900 10 \"x\"", "done"],
            earlier: ["- “open Photos”: Opened Photos."])
        precondition(game.log == ["open Photos", "tap 200,300"])
        precondition(!views[0].contains("picture of") && views[1].hasSuffix("picture of home"))
        precondition(views[0].hasPrefix("Earlier requests") && views[0].contains("Opened Photos."))
        precondition(views[3].contains("900 10 is outside the picture"))
        precondition(views[2].contains("The screen didn't change"))
        game.onTap = { _ in game.drawn = " after" }
        let (_, changed) = try await go(game, ["open \"Photos\"", "tap at 200 300 \"Play\"", "done"])
        precondition(changed[2].hasSuffix("picture of home after") && !changed[2].contains("didn't change"))
        // It asks when either the screen or ChatGPT says it matters. A name from the picture is enough for an unnamed button.
        for (node, what, log) in [
            (button("", 9, 100), "Send", ["confirm Tap “Send” in Photos?", "tap "]),
            (
                button("Delete", 9, 100), "Arrow",
                ["confirm Tap “Delete” (described as “Arrow”) in Photos?", "tap Delete"]
            ),
            (button("", 9, 100), "Filter", ["tap "]),
            (button("", 9, 100), "", ["confirm Tap something unnamed in Photos?", "tap "]),
        ] {
            let spot = phone([window, node])
            _ = try await go(spot, ["open \"Photos\"", "tap at 5 105 \"\(what)\"", "done"])
            precondition(spot.log == ["open Photos"] + log, "\(spot.log)")
        }
        let hidden = phone([window, button("Password", 50, 100)])
        _ = try await go(hidden, ["open \"Photos\"", "tap at 5 105 \"Password\"", "done"])
        precondition(hidden.log == ["open Photos"])

        // Return can send too, except in a search field or a page of text.
        let form = phone([button("Name", 49, focused: true)])
        form.allow = false
        let (returned, _) = try await go(form, ["open \"Contacts\"", "press return"])
        precondition(returned == .review("Stopped before pressing Return."))
        let search = phone([button("Search", 45, focused: true)])
        _ = try await go(search, ["open \"Maps\"", "type \"cafe\"\npress return", "press return", "done"])
        precondition(search.log == ["open Maps", "type cafe in Search", "enter"])
        let changedFocus = phone([button("Search", 45, focused: true), button("Message", 49)])
        _ = try await go(changedFocus, ["open \"Maps\"", "type #2 \"hi\"\npress return", "done"])
        precondition(changedFocus.log == ["open Maps", "type hi in Message"])
        // So a line break can't stand in for Return.
        let line = phone([button("Message", 49)])
        _ = try await go(line, ["open \"Messages\"", "type #1 \"hi\\n\"", "done"])
        precondition(line.log == ["open Messages"])

        // It finds apps it doesn't know by name, and says when one isn't there.
        let other = phone([button("Match")])
        _ = try await go(other, ["open \"Bumble\"", "tap #1", "done"])
        precondition(other.log == ["open Bumble", "tap Match"])
        other.missing = ["Bumbl"]
        let (_, absent) = try await go(other, ["open \"Bumbl\"", "done"])
        precondition(absent[1].contains("Nothing is open yet.") && absent[1].contains("no app with that name"))
        other.late = ["Fitness"]
        let (_, waited) = try await go(other, ["open \"Fitness\"", "done"])
        precondition(waited[1].contains("didn’t open in time") && !waited[1].contains("no app with that name"))

        // A tap that opens another app carries on there.
        let link = phone([PhoneNode(type: 2, label: "Mail", width: 400, height: 800), button("example.com")])
        link.screens["web"] = [PhoneNode(type: 2, label: "Safari", width: 400, height: 800), button("Reload")]
        link.moves = ["example.com": "web"]
        let (_, followed) = try await go(link, ["open \"Mail\"", "tap #1", "done"])
        precondition(followed[1].contains("App in front: Mail") && followed[2].contains("App in front: Safari"))
        precondition(followed[2].contains("- now in Safari"))

        // It remembers what it noted, without counting that as doing something.
        let (_, noted) = try await go(
            link, ["open \"Safari\"", "note \"Order 12\"\ntap #1", "note \"Total 40\"\ndone \"It’s 40.\""])
        precondition(noted[2].contains("- noted: Order 12\n- tapped “Reload”"))

        // A question is answered and the same task goes on, before or after opening an app.
        let lunch = phone([button("New")])
        lunch.answers = ["Friday at noon", "Yes"]
        let (booked, replies) = try await go(
            lunch, ["ask \"When?\"", "open \"Calendar\"", "tap #1\nask \"An hour long?\"\ntap #1", "done \"Added.\""])
        precondition(booked == .done("Added."))
        precondition(lunch.log == ["ask When?", "open Calendar", "tap New", "ask An hour long?"])
        precondition(replies[1].contains("they said \"Friday at noon\"") && replies[3].contains("they said \"Yes\""))
        lunch.answers = [nil]
        let (quit, _) = try await go(lunch, ["ask \"When?\""])
        precondition(quit == .review("Stopped."))

        // Holding, swiping, replacing, and controls no tap can set.
        let alarm = phone([button("7", 39), button("Label", 49), button("Volume", 33), button("Delete")])
        _ = try await go(
            alarm,
            [
                "open \"Clock\"",
                "set #1 \"6\"\nreplace #2 \"Gym\"\nset #3 \"50\"\nhold #2\nswipe left #2\nhold #4\nset #3 \"loud\"",
                "set #2 \"6\"", "done",
            ])
        precondition(
            alarm.log == [
                "open Clock", "set picker to 6", "replace Gym in Label", "set slider to 50", "hold Label",
                "confirm Swipe left on “Label” in Clock? This can archive or delete it.", "swipe left Label",
                "confirm Hold “Delete” in Clock?", "hold Delete",
            ], "\(alarm.log)")

        // Never a password, and never an app that holds them.
        let login = phone([button("Password", 50)])
        let (refused, _) = try await go(login, ["open \"Gmail\"", "type #1 \"hunter2\""])
        precondition(login.log == ["open Gmail"])
        guard case .review = refused else { preconditionFailure() }
        let wallet = phone([])
        let (_, told) = try await go(wallet, ["open \"Wallet\"", "done \"I can’t open Wallet.\""])
        precondition(wallet.log.isEmpty && told[1].contains("only the user uses that app"))

        // A control that's gone stops the rest of that reply, and the model hears about it.
        let moved = phone([button("One"), button("Two")])
        moved.gone = ["One"]
        let (_, heard) = try await go(moved, ["open \"Notes\"", "tap #1\ntap #2", "done"])
        precondition(moved.log == ["open Notes"] && heard[2].contains("“One” was gone, so nothing was touched"))
        precondition(heard[2].contains("The screen didn't change"))

        let below = phone([button("Notes"), button("Two")])
        below.hidden = ["Notes"]
        let (_, advised) = try await go(below, ["open \"Contacts\"", "tap #1\ntap #2", "done"])
        precondition(below.log == ["open Contacts"] && advised[2].contains("“Notes” is scrolled away or covered"))

        // It gives up instead of going around forever.
        let stuck = phone([button("Same")])
        let (gaveUp, _) = try await go(stuck, ["open \"Notes\"", "tap #1"])
        precondition(gaveUp == .review("Notes stopped changing, so Morse stopped. Check it before trying again."))
        precondition(stuck.log.count == 5)
        let busy = phone([button("Next")])
        var count = 0
        busy.onTap = { _ in
            count += 1
            busy.screens["home"] = [button("Next"), button("\(count)", 48)]
        }
        let (tired, _) = try await go(busy, ["open \"Notes\"", "tap #1"], turns: 8)
        guard case .review(let reason) = tired, reason.hasPrefix("That took too long") else { preconditionFailure() }
    }

    @MainActor static func checkCalculator() async throws {
        // As Calculator on iOS 27.3 lists itself: the display is a group with the same text inside.
        func keypad(clear: String, _ shown: String) -> [PhoneNode] {
            [
                PhoneNode(type: 2, label: "Calculator", width: 400, height: 800),
                PhoneNode(type: 1, label: "Edit field", value: shown, parent: 0),
                PhoneNode(type: 48, label: "Edit field", value: shown, parent: 1),
            ]
                + ["Delete", clear, "Percent", "Divide", "Multiply", "Subtract", "Add", "Equals"].map {
                    PhoneNode(type: 20, label: $0)
                } + (0...9).map { PhoneNode(type: 20, label: "\($0)") }
        }
        let math = Calculation(left: 47, operation: .multiply, right: 83)
        for leftover in [false, true] {
            let phone = PretendPhone()
            phone.screens["home"] = keypad(clear: leftover ? "Clear" : "All Clear", leftover ? "78" : "0")
            phone.onTap = { if $0 == "Equals" { phone.screens["home"] = keypad(clear: "Clear", "3,901") } }
            let result = try await CalculatorRun(hands: phone).enter(math)
            precondition(result == .shown)
            precondition(
                phone.log == ["open Calculator"] + (leftover ? ["tap Clear"] : [])
                    + ["4", "7", "Multiply", "8", "3", "Equals"].map { "tap \($0)" })
        }
        let wrong = PretendPhone()
        wrong.screens["home"] = keypad(clear: "AC", "13,901")
        let unproven = try await CalculatorRun(hands: wrong).enter(math)
        precondition(unproven == .entered("13,901"))
        // A lost tap leaves the wrong number up. The 4 key isn't the answer.
        let lost = PretendPhone()
        lost.screens["home"] = keypad(clear: "AC", "2")
        let short = try await CalculatorRun(hands: lost).enter(.init(left: 2, operation: .multiply, right: 2))
        precondition(short == .entered("2"))
        let other = PretendPhone()
        other.screens["home"] = [PhoneNode(type: 9, label: "Convert")]
        let missing = try await CalculatorRun(hands: other).enter(math)
        precondition(missing == .noKeys("Convert") && other.log == ["open Calculator"])
    }
}
