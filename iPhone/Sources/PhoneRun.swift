import Foundation
import MorseSafety

/// How a run touches the phone. The app drives other apps; tests use a pretend one.
@MainActor protocol PhoneHands {
    /// Any app on the phone, by name. Throws `missing` if there's none, `refused` if it won't open.
    func open(_ name: String) async throws
    /// Everything on screen in the app Morse is using. The first node is the app itself.
    func look() async throws -> [PhoneNode]
    /// A JPEG of the app at one pixel per point, or nil if there isn't a usable one.
    func picture() async -> Data?
    func tap(_ item: PhoneScreen.Item) async throws
    func tap(x: Int, y: Int) async throws
    func hold(_ item: PhoneScreen.Item) async throws
    func swipe(_ item: PhoneScreen.Item, left: Bool) async throws
    func set(_ item: PhoneScreen.Item, to value: String) async throws
    func type(_ text: String, into item: PhoneScreen.Item, replacing: Bool) async throws
    func enter(in item: PhoneScreen.Item) async throws
    func scroll(down: Bool) async throws
    /// Ask in Morse, then bring the app back. False if the user says no.
    func confirm(_ question: String) async throws -> Bool
    /// The user's answer, or nil if they stop instead.
    func ask(_ question: String) async throws -> String?
    func pause(_ milliseconds: Int) async throws
}

enum PhoneFailure: Error, Equatable {
    /// The control isn't there any more. Nothing was touched.
    case missing
    /// It's scrolled away or behind something. Nothing was touched.
    case hidden
    /// The touch may have landed. Look again, never repeat it blindly.
    case uncertain
    /// It doesn't take that value or won't open, and why.
    case refused(String)
    /// The run can't go on.
    case stopped(String)

    /// Whether ChatGPT can try something else when an app doesn't open.
    var keepsGoing: Bool {
        switch self {
        case .missing, .refused: true
        default: false
        }
    }
}

/// Look, decide, act, look again. Works on any app because it only knows what's on screen.
@MainActor struct PhoneRun {
    enum Outcome: Equatable, Sendable {
        case done(String)
        case review(String)
    }

    let hands: any PhoneHands
    /// ChatGPT, given one turn's text and picture.
    let plan: (String, Data?) async throws -> String
    /// What was asked before, and how it went.
    var earlier: [String] = []
    /// The date and time, so “tomorrow at 3” means something.
    var now = ""
    var turns = 30
    var most = 100

    func run(_ task: String) async throws -> Outcome {
        var app: String?
        var screen: PhoneScreen?
        var picture: Data?
        var steps: [String] = []
        var taken = 0
        var still = 0
        for _ in 0..<turns {
            try Task.checkCancellation()
            let reply = try await plan(
                PhonePrompt.turn(
                    task: task, now: now, earlier: earlier, screen: screen, steps: steps, unchanged: still > 0), picture
            )
            try Task.checkCancellation()
            let lines = reply.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            // A question answered in prose is still an answer, as long as nothing was started.
            if app == nil, let first = lines.first, (try? PhoneStep(first)) == nil {
                return .done(reply.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            if lines.isEmpty { steps.append("sent nothing") }
            var acted = false, asked = false
            lines: for line in lines {
                try Task.checkCancellation()
                let step: PhoneStep
                do { step = try PhoneStep(line) } catch {
                    steps.append("couldn't read a command: \(error.reason)")
                    break
                }
                switch step {
                case .done(let text):
                    // Written before seeing what the steps above did. Look first.
                    if acted { break lines }
                    return .done(text)
                case .note(let text):
                    steps.append("noted: \(text)")
                    continue lines
                case .ask(let question):
                    guard let answer = try await hands.ask(question) else { return .review("Stopped.") }
                    steps.append("asked the user \"\(question)\" and they said \"\(answer)\"")
                    asked = true
                    break lines
                default: break
                }
                // A previous step can move the cursor to a field where Return sends.
                if acted, case .enter = step { break lines }
                guard taken < most else { return .review("That took too many steps, so Morse stopped.") }
                taken += 1
                if case .open(let name) = step {
                    let name = PhoneApp.named(name)?.name ?? name.trimmingCharacters(in: .whitespaces)
                    if PhoneApp.offLimits.contains(where: { $0.name.lowercased() == name.lowercased() }) {
                        steps.append("couldn't open \(name): only the user uses that app")
                        break
                    }
                    do {
                        try await hands.open(name)
                        app = name
                        acted = true
                        steps.append("opened \(name)")
                    } catch let failure as PhoneFailure where failure.keepsGoing {
                        app = nil
                        screen = nil
                        picture = nil
                        var why = "no app with that name is on this iPhone"
                        if case .refused(let reason) = failure { why = reason }
                        steps.append("couldn't open \"\(name)\": \(why)")
                    }
                    break
                }
                guard let app, let screen else {
                    steps.append("nothing is open yet")
                    break
                }
                do {
                    switch try await take(step, on: screen, in: app) {
                    case .did(let note):
                        acted = true
                        steps.append(note)
                        // Whatever was drawn at the next spot may have moved.
                        if case .tapAt = step { break lines }
                    case .couldNot(let note):
                        steps.append(note)
                        break lines
                    case .refused(let note): return .review(note)
                    }
                } catch PhoneFailure.missing {
                    steps.append("\(Self.name(step, on: screen)) was gone, so nothing was touched")
                    break
                } catch PhoneFailure.hidden {
                    steps.append(
                        "\(Self.name(step, on: screen)) is scrolled away or covered, so nothing was touched: scroll to it"
                    )
                    break
                } catch PhoneFailure.refused(let why) {
                    steps.append("\(Self.name(step, on: screen)) didn't take that: \(why)")
                    break
                } catch PhoneFailure.uncertain {
                    acted = true
                    steps.append("\(Self.name(step, on: screen)) may not have worked")
                    break
                }
            }
            guard let last = app else { continue }
            let next = try await settle(last, changed: acted ? screen : nil)
            if next.app != last { steps.append("now in \(next.app)") }
            app = next.app
            let view = await hands.picture()
            // With nothing to press on the list, only the picture can show a change.
            let same = next.list == screen?.list && (next.items.contains { $0.kind != "text" } || view == picture)
            still = same && !asked ? still + 1 : 0
            if still >= 4 {
                return .review("\(next.app) stopped changing, so Morse stopped. Check it before trying again.")
            }
            screen = next
            picture = view
        }
        return .review("That took too long, so Morse stopped. Check \(app ?? "your phone") before trying again.")
    }

    private enum Taken { case did(String), couldNot(String), refused(String) }

    private func take(_ step: PhoneStep, on screen: PhoneScreen, in app: String) async throws -> Taken {
        switch step {
        case .tap(let number):
            guard let item = screen.item(number) else { return .couldNot("#\(number) isn't on the list") }
            guard item.node.enabled else { return .couldNot("\(item.name) is turned off") }
            if Self.risky(item), try await !hands.confirm("Tap \(item.name) in \(app)?") {
                return .refused("Stopped before tapping \(item.name).")
            }
            try await hands.tap(item)
            return .did("tapped \(item.name)")
        case .hold(let number), .swipe(_, let number):
            guard let item = screen.item(number) else { return .couldNot("#\(number) isn't on the list") }
            if case .swipe(let left, _) = step {
                let direction = left ? "left" : "right"
                guard
                    try await hands.confirm(
                        "Swipe \(direction) on \(item.name) in \(app)? This can archive or delete it.")
                else {
                    return .refused("Stopped before swiping.")
                }
                try await hands.swipe(item, left: left)
                return .did("swiped \(direction) on \(item.name)")
            }
            if Self.risky(item), try await !hands.confirm("Hold \(item.name) in \(app)?") {
                return .refused("Stopped before holding \(item.name).")
            }
            try await hands.hold(item)
            return .did("held \(item.name)")
        case .set(let number, let value):
            guard let item = screen.item(number) else { return .couldNot("#\(number) isn't on the list") }
            guard item.adjustable else { return .couldNot("\(item.name) isn't a picker or a slider") }
            guard item.node.type != 33 || Double(value) != nil else {
                return .couldNot("a slider takes a number from 0 to 100")
            }
            try await hands.set(item, to: value)
            return .did("set \(item.name) to \(value)")
        case .tapAt(let x, let y, let what):
            guard x >= 0, y >= 0, Double(x) < screen.width, Double(y) < screen.height else {
                return .couldNot("\(x) \(y) is outside the picture")
            }
            let found = screen.item(x: x, y: y)
            guard found?.secure != true else { return .couldNot("that's a password field") }
            guard found?.node.enabled != false else { return .couldNot("that control is turned off") }
            // Ask if either name suggests the action has consequences.
            let risk = Self.risky(what) || found.map { !$0.label.isEmpty && Self.risky($0) } == true
            let description = what.isEmpty ? "something unnamed" : "“\(what)”"
            let name =
                if let found, !found.label.isEmpty, found.label != what {
                    what.isEmpty ? found.name : "\(found.name) (described as \(description))"
                } else {
                    description
                }
            if risk, try await !hands.confirm("Tap \(name) in \(app)?") {
                return .refused("Stopped before tapping \(name).")
            }
            if let found, !["text", "image", "item"].contains(found.kind) {
                try await hands.tap(found)
            } else {
                // A point has no stable control identifier. Discard it if the screen moved.
                let current = try await hands.look()
                guard PhoneScreen(app: app, nodes: current) == screen else { throw PhoneFailure.missing }
                try await hands.tap(x: x, y: y)
            }
            return .did("tapped \(name) at \(x) \(y)")
        case .type(_, let text), .replace(_, let text):
            let replacing: Bool, number: Int?
            switch step {
            case .replace(let field, _): (replacing, number) = (true, field)
            case .type(let field, _): (replacing, number) = (false, field)
            default: (replacing, number) = (false, nil)
            }
            let item: PhoneScreen.Item
            if let number {
                guard let found = screen.item(number) else { return .couldNot("#\(number) isn't on the list") }
                item = found
            } else {
                guard let found = screen.items.first(where: { $0.node.focused && $0.editable }) else {
                    return .couldNot("no field is focused: use type #N")
                }
                item = found
            }
            guard !item.secure else {
                return .refused("Morse doesn’t type passwords. Enter it yourself, then try again.")
            }
            guard item.editable else { return .couldNot("\(item.name) isn't a field") }
            if replacing && ![45, 49].contains(item.node.type) {
                return .couldNot("Morse can only replace text in a single-line field")
            }
            // A line break in a one-line field presses Return, which can send.
            guard item.node.type == 52 || !text.contains(where: \.isNewline) else {
                return .couldNot("\(item.name) takes one line")
            }
            try await hands.type(text, into: item, replacing: replacing)
            return .did(
                replacing ? "replaced what was in \(item.name) with \"\(text)\"" : "typed \"\(text)\" in \(item.name)")
        case .enter:
            guard let field = screen.items.first(where: { $0.node.focused && $0.editable && !$0.secure }) else {
                return .couldNot("no editable field is focused")
            }
            if field.node.type != 45, field.node.type != 52,
                try await !hands.confirm("Press Return in \(app)?")
            {
                return .refused("Stopped before pressing Return.")
            }
            try await hands.enter(in: field)
            return .did("pressed return")
        case .scroll(let down):
            try await hands.scroll(down: down)
            return .did("scrolled \(down ? "down" : "up")")
        case .wait(let time):
            try await hands.pause(time)
            return .did("waited \(time) ms")
        case .open, .note, .ask, .done: return .couldNot("out of place")
        }
    }

    /// The Mac assistant's rule, plus controls nobody has named. Opening a page that's only about
    /// privacy or passwords is fine: Morse never types one.
    static func risky(_ item: PhoneScreen.Item) -> Bool {
        if item.editable { return false }
        // A keypad's own Delete only takes back a digit.
        if item.kind == "key", item.label.lowercased() == "delete" { return false }
        return risky(item.label) || ConsequentialLabel.matches(item.node.label, skippingTopics: true)
    }

    static func risky(_ label: String) -> Bool {
        label.isEmpty || ConsequentialLabel.matches(label, skippingTopics: true)
    }

    private static func name(_ step: PhoneStep, on screen: PhoneScreen) -> String {
        switch step {
        case .tap(let number), .type(.some(let number), _), .hold(let number), .swipe(_, let number),
            .replace(let number, _), .set(let number, _):
            screen.item(number)?.name ?? "#\(number)"
        case .tapAt(_, _, let what): "“\(what)”"
        case .enter: "pressing return"
        case .scroll: "scrolling"
        default: "that step"
        }
    }

    /// Apps animate, and can take a moment to start. Wait until two looks agree, and longer while
    /// the screen is still what it was before Morse touched it.
    private func settle(_ app: String, changed before: PhoneScreen?) async throws -> PhoneScreen {
        func look() async throws -> PhoneScreen {
            PhoneScreen(app: app, nodes: try await hands.look())
        }
        var last = try await look()
        for tries in 0..<10 {
            try await hands.pause(120)
            let next = try await look()
            let same = next.app == before?.app && next.list == before?.list
            if next == last, !next.items.isEmpty, !same || tries >= 3 { return next }
            last = next
        }
        return last
    }
}

/// Simple sums need no model: the answer is known and the keys are named.
@MainActor struct CalculatorRun {
    let hands: any PhoneHands

    enum Result: Equatable { case shown, entered(String), noKeys(String) }

    private static let names = [
        "×": ["×", "multiply", "times"], "+": ["+", "add", "plus"], "−": ["−", "-", "subtract", "minus"],
        "=": ["=", "equals"],
    ]

    func enter(_ math: Calculation) async throws -> Result {
        try await hands.open(PhoneApp.calculator.name)
        // Calculator comes forward before its keypad appears.
        var screen = PhoneScreen(app: "Calculator", nodes: [])
        var keys: [PhoneScreen.Item] = []
        for attempt in 0..<25 {
            if attempt > 0 { try await hands.pause(200) }
            screen = PhoneScreen(app: "Calculator", nodes: try await hands.look())
            keys = math.keys.compactMap { screen.control(Self.names[$0] ?? [$0]) }
            if keys.count == math.keys.count, screen.control(["AC", "All Clear", "C", "Clear"]) != nil { break }
            keys = []
        }
        guard !keys.isEmpty else {
            return .noKeys(screen.items.filter { $0.kind != "text" }.prefix(24).map(\.label).joined(separator: ", "))
        }
        // It says Clear instead of All Clear while a number is on screen.
        if let clear = screen.control(["C", "Clear"]) { try await hands.tap(clear) }
        for key in keys {
            try Task.checkCancellation()
            try await hands.tap(key)
        }
        // The display can be listed as a group instead of text. A key with the same digit proves nothing.
        var display: [PhoneScreen.Item] = []
        for attempt in 0..<10 {
            if attempt > 0 { try await hands.pause(100) }
            let shown = PhoneScreen(app: "Calculator", nodes: try await hands.look())
            display = shown.items.filter { ["text", "item", "field", "text area"].contains($0.kind) }
            if display.contains(where: { Self.reads($0, math.result) }) { return .shown }
        }
        return .entered(display.prefix(6).map { $0.value.isEmpty ? $0.label : $0.value }.joined(separator: ", "))
    }

    private static func reads(_ item: PhoneScreen.Item, _ number: Int) -> Bool {
        [item.label, item.value].contains { text in
            let plain = text.filter { $0.isNumber || "-−.".contains($0) }.replacingOccurrences(of: "−", with: "-")
            return plain == String(number) && !text.contains(where: \.isLetter)
        }
    }
}
