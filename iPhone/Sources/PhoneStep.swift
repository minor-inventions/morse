import Foundation

/// One line of a plan. The same form as the Mac assistant's commands, with fewer of them.
enum PhoneStep: Equatable, Sendable {
    case open(String)
    case tap(Int)
    /// A spot in the picture, and what's there.
    case tapAt(Int, Int, String)
    /// Touch and hold, for a menu.
    case hold(Int)
    case swipe(left: Bool, Int)
    case type(Int?, String)
    /// Put this in place of what's in the field.
    case replace(Int, String)
    /// A picker wheel's value, or a slider's percentage.
    case set(Int, String)
    case enter
    case scroll(down: Bool)
    case wait(Int)
    /// Something to remember for later turns.
    case note(String)
    case ask(String)
    case done(String)

    struct Unreadable: Error, Equatable { let reason: String }

    /// Strict. A line it can't read exactly is an error, never a guess.
    init(_ line: String) throws(Unreadable) {
        var words = try Self.split(line)
        guard !words.isEmpty, case .bare(let name) = words.removeFirst() else { throw Unreadable(reason: "no command") }
        switch (name.lowercased(), words.count) {
        case ("open", 1): self = .open(words[0].text)
        case ("tap", 1), ("click", 1), ("press", 1):
            if let number = words[0].number {
                self = .tap(number)
            } else if name.lowercased() == "press", ["return", "enter"].contains(words[0].text.lowercased()) {
                self = .enter
            } else {
                throw Unreadable(reason: "\(name) takes #N")
            }
        case ("tap", 4), ("click", 4), ("press", 4):
            guard case .bare("at") = words[0], let x = Int(words[1].text), let y = Int(words[2].text),
                case .quoted(let what) = words[3]
            else { throw Unreadable(reason: "tap at takes X, Y and what's there in quotes") }
            self = .tapAt(x, y, what)
        case ("hold", 1):
            guard let number = words[0].number else { throw Unreadable(reason: "hold takes #N") }
            self = .hold(number)
        case ("swipe", 2):
            guard let left = ["left": true, "right": false][words[0].text.lowercased()], let number = words[1].number
            else {
                throw Unreadable(reason: "swipe takes left or right and #N")
            }
            self = .swipe(left: left, number)
        case ("replace", 2), ("set", 2):
            guard let number = words[0].number, case .quoted(let text) = words[1] else {
                throw Unreadable(reason: "\(name) takes #N and quoted text")
            }
            self = name.lowercased() == "set" ? .set(number, text) : .replace(number, text)
        case ("type", 1):
            guard case .quoted(let text) = words[0] else { throw Unreadable(reason: "type takes quoted text") }
            self = .type(nil, text)
        case ("type", 2):
            guard let number = words[0].number, case .quoted(let text) = words[1] else {
                throw Unreadable(reason: "type takes #N and quoted text")
            }
            self = .type(number, text)
        case ("scroll", 1):
            switch words[0].text.lowercased() {
            case "down": self = .scroll(down: true)
            case "up": self = .scroll(down: false)
            default: throw Unreadable(reason: "scroll takes up or down")
            }
        case ("wait", 1):
            guard let time = Int(words[0].text), (0...3000).contains(time) else {
                throw Unreadable(reason: "wait is 0 to 3000")
            }
            self = .wait(time)
        case ("ask", 1), ("done", 1), ("say", 1), ("note", 1):
            guard case .quoted(let text) = words[0] else { throw Unreadable(reason: "\(name) takes quoted text") }
            switch name.lowercased() {
            case "ask": self = .ask(text)
            case "note": self = .note(text)
            default: self = .done(text)
            }
        case ("done", 0): self = .done("Done.")
        default: throw Unreadable(reason: "unknown command")
        }
    }

    private enum Word {
        case bare(String), quoted(String)
        var text: String {
            switch self {
            case .bare(let text), .quoted(let text): text
            }
        }
        var number: Int? {
            guard case .bare(let text) = self, text.hasPrefix("#") else { return nil }
            let digits = text.dropFirst()
            guard digits.allSatisfy({ $0.isASCII && $0.isNumber }), let index = Int(digits), index > 0 else {
                return nil
            }
            return index
        }
    }

    private static func split(_ line: String) throws(Unreadable) -> [Word] {
        var words: [Word] = []
        var rest = Substring(line)
        while true {
            rest = rest.drop(while: \.isWhitespace)
            guard let first = rest.first else { return words }
            if first != "\"" {
                let word = rest.prefix { !$0.isWhitespace && $0 != "\"" }
                words.append(.bare(String(word)))
                rest = rest.dropFirst(word.count)
                continue
            }
            rest = rest.dropFirst()
            var text = ""
            var closed = false
            while let character = rest.popFirst() {
                if character == "\"" {
                    closed = true
                    break
                }
                guard character == "\\" else {
                    text.append(character)
                    continue
                }
                switch rest.popFirst() {
                case "n": text.append("\n")
                case "\"": text.append("\"")
                case "\\": text.append("\\")
                default: throw Unreadable(reason: "unknown escape")
                }
            }
            guard closed else { throw Unreadable(reason: "missing closing quote") }
            words.append(.quoted(text))
        }
    }
}
