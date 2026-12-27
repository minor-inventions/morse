/// The keys `press` can name, with their macOS virtual key codes (ANSI layout), which the
/// executor posts. Names are what the planner writes, lowercased; some keys have two.
public enum KeyCodes {
    public static let codes: [String: UInt16] = {
        var codes: [String: UInt16] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
            "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
            "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
            "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46,
            ".": 47, "`": 50,
            "return": 36, "tab": 48, "space": 49, "delete": 51, "escape": 53, "forwarddelete": 117,
            "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
            "left": 123, "right": 124, "down": 125, "up": 126,
        ]
        let functionKeys: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        for (index, code) in functionKeys.enumerated() { codes["f\(index + 1)"] = code }
        return codes
    }()

    /// Other names models write for the same keys.
    static let aliases: [String: String] = [
        "enter": "return", "esc": "escape", "backspace": "delete", "del": "forwarddelete",
        "arrowleft": "left", "arrowright": "right", "arrowup": "up", "arrowdown": "down",
        "page_up": "pageup", "page_down": "pagedown", "plus": "=", "minus": "-", "comma": ",", "period": ".",
        "slash": "/",
    ]

    static let modifiers: [String: KeyChord.Modifier] = [
        "cmd": .command, "command": .command, "⌘": .command, "meta": .command, "super": .command,
        "ctrl": .control, "control": .control, "⌃": .control,
        "opt": .option, "option": .option, "alt": .option, "⌥": .option,
        "shift": .shift, "⇧": .shift, "fn": .function,
    ]

    /// `cmd+shift+t`, or nil when a part isn't a key this table has.
    static func chord(_ written: String) -> KeyChord? {
        let parts = written.lowercased().split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        var names = parts
        // `+` alone, or `cmd++`: the + key, which is = on the keyboard.
        if written == "+" {
            names = ["="]
        } else if written.hasSuffix("++") {
            names = Array(parts.dropLast(2)) + ["="]
        }
        guard let last = names.last, !last.isEmpty else { return nil }
        var held: [KeyChord.Modifier] = []
        for name in names.dropLast() {
            guard let modifier = modifiers[name] else { return nil }
            held.append(modifier)
        }
        let key = aliases[last] ?? last
        guard codes[key] != nil else { return nil }
        // Windows' keys for the two ends of a text. On a Mac they do nothing, and the ends are ⌘↑ and ⌘↓.
        if key == "home" || key == "end", held.contains(.command) || held.contains(.control) {
            held.removeAll { $0 == .control || $0 == .command }
            return KeyChord(held + [.command], key == "home" ? "up" : "down")
        }
        return KeyChord(held, key)
    }
}
