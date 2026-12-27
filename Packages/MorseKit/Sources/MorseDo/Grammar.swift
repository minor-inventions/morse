import Foundation
import MorseCalendar

/// Why a line isn't a command. Names the problem, never repeats the line.
public struct LineError: Error, Sendable, Equatable, CustomStringConvertible {
    public let reason: String

    init(_ reason: String) { self.reason = reason }

    public var description: String { reason }
}

extension AgentCommand {
    /// Reads one line of the planner's reply (Freefall's grammar, `PlannerPrompt.grammar`).
    /// Strict: anything it can't read exactly is an error, never a guess, since the line
    /// becomes input on the user's Mac.
    public static func parse(_ line: String) throws(LineError) -> AgentCommand {
        try parse(line, richAnswer: false)
    }

    static func parse(_ line: String, richAnswer: Bool) throws(LineError) -> AgentCommand {
        let tokens = try Token.split(line)
        guard case .word(let first)? = tokens.first else { throw LineError("no command") }
        var arguments = Arguments(tokens.dropFirst())
        let command: AgentCommand
        switch first.lowercased() {
        case "move": command = try .move(arguments.point())
        case "click":
            // Models write `click #N` for a listed control: that's pressing it.
            if let control = arguments.optionalControl() {
                command = .pressControl(control)
                break
            }
            let point = try arguments.point()
            // At most one button and one count, in either order.
            var button: MouseButton?
            var count: Int?
            while let word = arguments.optionalWord()?.lowercased() {
                if button == nil, let named = MouseButton(rawValue: word) {
                    button = named
                } else if count == nil, word.hasPrefix("x"), let n = digits(word.dropFirst()), (1...3).contains(n) {
                    count = n
                } else {
                    throw LineError("click takes one button (left, right, middle) and one count (x1 to x3)")
                }
            }
            command = .click(point, button: button ?? .left, count: count ?? 1)
        case "double": command = try .double(arguments.point())
        case "drag": command = try .drag(from: arguments.point(), to: arguments.point())
        case "scroll":
            let point = try arguments.point()
            command = try .scroll(at: point, dx: arguments.integer(), dy: arguments.integer())
        case "type":
            if let control = arguments.optionalControl() {
                command = try .typeInto(control, arguments.quoted("type #N"))
            } else {
                command = try .type(arguments.quoted("type"))
            }
        case "press", "key":
            if let control = arguments.optionalControl() {
                command = .pressControl(control)
            } else {
                let written = try arguments.word("a key, such as return or cmd+l")
                guard let chord = KeyCodes.chord(written) else { throw LineError("unknown key") }
                command = .press(chord)
            }
        case "focus":
            guard let control = arguments.optionalControl() else { throw LineError("focus takes #N") }
            command = .focus(control)
        case "choose", "select":
            guard let control = arguments.optionalControl() else { throw LineError("choose takes #N and an option") }
            command = try .choose(control, arguments.quoted("choose #N"))
        case "open": command = try .open(OpenTarget.read(arguments.text("open")))
        case "wait":
            let ms = try arguments.integer()
            guard (0...longestWait).contains(ms) else { throw LineError("wait is 0 to \(longestWait) ms") }
            command = .wait(ms)
        case "say": command = try .say(plain(arguments.quoted("say")))
        case "point", "circle", "highlight", "arrow":
            command = try .show(GuideMark.read(first.lowercased(), &arguments))
        case "calendar": command = try .calendar(CalendarStep.read(&arguments))
        case "volume": command = try .volume(VolumeStep.read(&arguments))
        case "gmail": command = try .open(.gmail(GmailLink.read(&arguments)))
        case "ask":
            let question = try arguments.quoted("ask")
            command = try Self.ask(question: question, &arguments)
        case "done":
            // `done` ends the run and posts nothing, so stray text after it (a model's trailing
            // token) doesn't keep a finished task from finishing. Only a quoted summary is kept.
            let summary = arguments.optionalQuoted().map { richAnswer ? $0 : plain($0) }
            arguments = Arguments(ArraySlice<Token>())
            command = .done(summary)
        default:
            // `#39` alone: a control with its command left out. Never guessed.
            if Self.control(first) { throw LineError("a line starts with its command, as in click #N") }
            throw LineError("unknown command")
        }
        guard arguments.isEmpty else { throw LineError("too many arguments") }
        return command
    }

    /// Spoken responses and live captions use plain words.
    static func plain(_ text: String) -> String {
        ["**", "__", "`"].reduce(text) { $0.replacingOccurrences(of: $1, with: "") }
    }

    /// `ask "question" ["choice"…]`. A choice is sent as the user's next request when clicked,
    /// so it must show whole on its button: one short line, no two alike.
    private static func ask(question: String, _ arguments: inout Arguments) throws(LineError) -> AgentCommand {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { throw LineError("ask needs a question") }
        var choices: [String] = []
        while let written = arguments.optionalQuoted() {
            let choice = written.trimmingCharacters(in: .whitespaces)
            guard !choice.isEmpty, !choice.contains(where: \.isNewline), choice.count <= AgentCommand.longestChoice
            else { throw LineError("each choice is one line of at most \(AgentCommand.longestChoice) characters") }
            guard !choices.contains(choice) else { throw LineError("each choice is different") }
            choices.append(choice)
        }
        guard choices.count <= AgentCommand.mostChoices else {
            throw LineError("ask offers at most \(AgentCommand.mostChoices) choices")
        }
        return .ask(question, choices: choices)
    }

    /// Whether a line that couldn't be read was meant as a step: it starts with a command's name
    /// (`click#39` too) or a control's number (`#39`, its command left out), not with prose or
    /// a Markdown heading.
    static func meant(_ line: String) -> Bool {
        guard let first = line.split(whereSeparator: \.isWhitespace).first?.lowercased() else { return false }
        return control(first) || names.contains { first == $0 || first.hasPrefix($0 + "#") }
    }

    /// `#` and a digit: a control's number.
    static func control(_ word: some StringProtocol) -> Bool {
        word.hasPrefix("#") && word.dropFirst().first.map { $0.isASCII && $0.isNumber } == true
    }

    /// Every command `parse` reads.
    static let names: Set<String> = [
        "move", "click", "double", "drag", "scroll", "type", "press", "key", "focus", "choose", "select", "open",
        "wait", "say", "ask",
        "done", "point", "circle", "highlight", "arrow", "calendar", "gmail", "volume",
    ]
}

extension GuideMark {
    /// `circle #N`, `point X Y`, `highlight #N`, `arrow #N ["words"]`.
    static func read(_ name: String, _ arguments: inout Arguments) throws(LineError) -> GuideMark {
        guard let kind = Kind(rawValue: name) else { throw LineError("unknown command") }
        let target: Target
        if let control = arguments.optionalControl() {
            target = .control(control)
        } else {
            guard kind != .highlight else { throw LineError("highlight takes #N") }
            target = try .pixel(arguments.point())
        }
        return GuideMark(kind, target, text: kind == .arrow ? arguments.optionalQuoted() : nil)
    }
}

extension CalendarStep {
    /// `calendar find DAY [DAY] [where] [notes]`.
    static func read(_ arguments: inout Arguments) throws(LineError) -> CalendarStep {
        let action = try arguments.word("find").lowercased()
        switch action {
        case "find":
            var words: [String] = []
            var details: CalendarDetails = []
            while let word = arguments.optionalWord() ?? arguments.optionalQuoted() {
                switch word.lowercased() {
                case "where", "location", "+where": details.insert(.location)
                case "notes", "+notes": details.insert(.notes)
                default:
                    guard details.isEmpty else { throw LineError("calendar find takes where and notes last") }
                    words.append(word)
                }
            }
            let range = words.joined(separator: " ")
            guard !range.isEmpty else { throw LineError("calendar find takes a day or two: today, 2026-12-24") }
            guard CalendarDates().range(range) != nil else { throw LineError("calendar find can't read that day") }
            return .find(range, details: details)
        case "add":
            let title = try arguments.quoted("calendar add").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !title.contains(where: \.isNewline), title.count <= 200 else {
                throw LineError("calendar add takes a one-line title in double quotes")
            }
            let (start, length) = try when(&arguments, "calendar add")
            return .add(title: title, start: start, length: length)
        case "move":
            let event = try self.event(&arguments)
            let (start, length) = try when(&arguments, "calendar move")
            return .move(event: event, start: start, length: length)
        case "show", "open":
            return .show(event: try event(&arguments))
        default:
            throw LineError("calendar takes find, add, move or show")
        }
    }

    /// `E2`: an event the last find listed.
    private static func event(_ arguments: inout Arguments) throws(LineError) -> Int {
        let word = try arguments.word("an event from the last find, as E1").lowercased()
        guard word.hasPrefix("e"), let number = digits(word.dropFirst()), (1...CalendarDesk.mostEvents).contains(number)
        else { throw LineError("name an event from the last find, as E1") }
        return number
    }

    /// A start (one word, or quoted words) and an optional length, both readable now.
    private static func when(_ arguments: inout Arguments, _ command: String) throws(LineError) -> (String, String?) {
        let start = try arguments.text(command)
        guard CalendarDates().start(start) != nil else {
            throw LineError("\(command) can't read that start: write 2026-12-24T15:00 or \"thursday 15:00\"")
        }
        let length = arguments.optionalWord() ?? arguments.optionalQuoted()
        if let length, CalendarDates.length(length) == nil {
            throw LineError("\(command) takes a length such as 30m, 1h, 1h30m or allday")
        }
        return (start, length)
    }
}

extension OpenTarget {
    /// What `open` names: a mail draft, a web page (a bare domain gets `https://`), else an app.
    static func read(_ written: String) throws(LineError) -> OpenTarget {
        let text = written.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { throw LineError("open needs a name or an address") }
        // A line break would hide a scheme from the checks below.
        guard !text.contains(where: \.isNewline),
            !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else {
            throw LineError("open takes one line")
        }
        let lower = text.lowercased()
        if lower.hasPrefix("mailto:") {
            guard let url = URL(string: text), let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
                (parts.queryItems ?? []).allSatisfy({ ["subject", "body"].contains($0.name.lowercased()) })
            else { throw LineError("a mail draft takes only subject and body") }
            return .mail(url)
        }
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            guard let url = URL(string: text), url.host?.isEmpty == false else { throw LineError("not a web address") }
            return .web(url)
        }
        if isDomain(lower), let url = URL(string: "https://" + text) { return .web(url) }
        // Any other scheme (file:, javascript:, an app's own) is refused, not opened as a name.
        if lower.range(of: #"^[a-z][a-z0-9+.-]*:"#, options: .regularExpression) != nil {
            throw LineError("open takes an app, a web page or a mail draft")
        }
        return .app(text)
    }

    /// `gmail.com`, `github.com/trending`: letters for the last label, no spaces. A name
    /// ending like a file on a Mac (`Mail.app`, `report.pdf`) is a name, not a website.
    static func isDomain(_ text: String) -> Bool {
        let pattern = #"^([a-z0-9-]+\.)+([a-z]{2,})(:[0-9]+)?(/[^\s]*)?$"#
        guard text.range(of: pattern, options: .regularExpression) != nil else { return false }
        let host = text.split(separator: "/", maxSplits: 1)[0].split(separator: ":")[0]
        return !fileEndings.contains(String(host.split(separator: ".").last ?? ""))
    }

    static let fileEndings: Set<String> = [
        "app", "pdf", "txt", "md", "rtf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key",
        "html", "htm", "json", "csv", "swift", "py", "js", "ts", "png", "jpg", "jpeg", "gif", "heic", "mov", "mp4",
        "mp3", "zip", "dmg", "pkg",
    ]
}

/// A word, or text in double quotes with `\"`, `\\`, `\n` and `\t` read as escapes.
enum Token: Equatable {
    case word(String)
    case quoted(String)

    static func split(_ line: String) throws(LineError) -> [Token] {
        var tokens: [Token] = []
        var characters = line.makeIterator()
        var word = ""
        func endWord() {
            if !word.isEmpty { tokens.append(.word(word)) }
            word = ""
        }
        while let character = characters.next() {
            if character == "\"" && word.isEmpty {
                var text = ""
                var closed = false
                while let next = characters.next() {
                    if next == "\"" {
                        closed = true
                        break
                    }
                    guard next == "\\" else {
                        text.append(next)
                        continue
                    }
                    switch characters.next() {
                    case "n": text.append("\n")
                    case "t": text.append("\t")
                    case "\"": text.append("\"")
                    case "\\": text.append("\\")
                    case let other?: text += "\\" + String(other)
                    case nil: throw LineError("unclosed quote")
                    }
                }
                guard closed else { throw LineError("unclosed quote") }
                tokens.append(.quoted(text))
            } else if character.isWhitespace {
                endWord()
            } else {
                word.append(character)
            }
        }
        endWord()
        return tokens
    }
}

/// A command's arguments, read from the front.
struct Arguments {
    private var tokens: [Token]

    init(_ tokens: ArraySlice<Token>) { self.tokens = Array(tokens) }

    var isEmpty: Bool { tokens.isEmpty }

    mutating func word(_ expected: String) throws(LineError) -> String {
        guard case .word(let word)? = tokens.first else { throw LineError("expected \(expected)") }
        tokens.removeFirst()
        return word
    }

    mutating func optionalWord() -> String? {
        guard case .word(let word)? = tokens.first else { return nil }
        tokens.removeFirst()
        return word
    }

    mutating func number() throws(LineError) -> Double {
        let word = try word("a number")
        guard let value = Double(word), value.isFinite else { throw LineError("expected a number") }
        return value
    }

    mutating func integer() throws(LineError) -> Int {
        let value = try number()
        guard value == value.rounded(), abs(value) < 1_000_000 else { throw LineError("expected a whole number") }
        return Int(value)
    }

    mutating func point() throws(LineError) -> PixelPoint {
        let x = try number()
        let y = try number()
        guard x >= 0, y >= 0 else { throw LineError("points are pixels in the picture, from 0") }
        return PixelPoint(x, y)
    }

    /// `#N`, consumed only when the next token is one.
    mutating func optionalControl() -> Int? {
        guard case .word(let word)? = tokens.first, word.hasPrefix("#"), let n = digits(word.dropFirst()), n > 0
        else { return nil }
        tokens.removeFirst()
        return n
    }

    mutating func optionalQuoted() -> String? {
        guard case .quoted(let text)? = tokens.first else { return nil }
        tokens.removeFirst()
        return text
    }

    mutating func quoted(_ command: String) throws(LineError) -> String {
        guard case .quoted(let text)? = tokens.first else { throw LineError("\(command) takes text in double quotes") }
        tokens.removeFirst()
        return text
    }

    /// Quoted text, or one bare word (`open gmail.com`).
    mutating func text(_ command: String) throws(LineError) -> String {
        switch tokens.first {
        case .quoted(let text)?, .word(let text)?:
            tokens.removeFirst()
            return text
        case nil: throw LineError("\(command) takes a name or an address")
        }
    }
}

/// A whole number written in plain digits only: not `+2`, not `٣`.
func digits(_ text: Substring) -> Int? {
    guard !text.isEmpty, text.count <= 6, text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
    return Int(text)
}
