import Foundation

/// A file name whose "dot swift" blurred when said fast: "app model docs work", "app model
/// dots web", "app model that's what", "app mode swift" → `AppModel.swift`, when that file
/// is a real name in the project or on screen. The stem is matched as `NearMisses` matches
/// any name; the tail only has to sound like "dot" and the file's own extension, so only
/// extensions the project's files really have are ever written.
extension NearMisses {
    /// File extensions said as one word, as `SpokenForms` lists them. A name ending in one
    /// of these is a file; "PillPanel.size" or "pillPanel.show" is a member, whose ending
    /// is an English word and never matched by sound.
    static let fileExtensions: Set<String> = [
        "swift", "json", "jason", "yaml", "toml", "java", "html", "ruby", "text", "kotlin", "dart", "scala",
        "plist", "lock",
    ]

    /// The one file whose stem starts at `index` and whose blurred tail follows it: how many
    /// tokens it covers and its name. Nil when none matches, or two do equally well.
    func tailMatch(at index: Int, of tokens: [Token], among candidates: [Name], in units: [UInt16])
        -> (length: Int, written: String)?
    {
        var best: (cost: Int, length: Int)?
        var winners: [String: Int] = [:]
        for name in candidates {
            guard let stemCount = name.stemCount, let ext = name.said.last else { continue }
            let stemEnd = index + stemCount
            for tailLength in 1...2 where stemEnd + tailLength <= tokens.count {
                let window = tokens[index..<(stemEnd + tailLength)]
                let tail = tokens[stemEnd..<(stemEnd + tailLength)]
                guard tail.allSatisfy({ !$0.isDot && !$0.listed && $0.part == nil }),
                    Self.isWhole(window), Self.isOneRun(window, in: units),
                    let tailCost = Self.tailCost(tail.map(\.word), ext: ext),
                    // With "swift" heard and only the dot lost, the stem may miss by a little more.
                    let stemCost = Self.cost(
                        Array(tokens[index..<stemEnd]), said: Array(name.said.prefix(stemCount)),
                        loose: tail.count == 1 && tail.first?.word == ext)
                else { continue }
                let cost = stemCost + tailCost
                if best == nil || cost < best!.cost {
                    best = (cost, stemCount + tailLength)
                    winners = [name.written: stemCount + tailLength]
                } else if cost == best!.cost, winners[name.written] == nil {
                    winners[name.written] = stemCount + tailLength
                }
            }
        }
        // Two files sounding the same is a tie, and a tie leaves the words as heard.
        guard winners.count == 1, let (written, length) = winners.first else { return nil }
        return (length, written)
    }

    /// How far the words heard after a file's stem are from "dot <ext>", or nil if they
    /// don't sound like it. Either the extension itself with the dot lost ("swift"), or
    /// something starting with the dot's sound and then the extension's first two sounds:
    /// "docs work", "dots web", "tox work", "that's what" for "dot swift". "That's fine" and
    /// "dock" are not: the "s w" of "swift" isn't there.
    static func tailCost(_ words: [String], ext: String) -> Int? {
        if words == [ext] { return 1 }
        let heard = words.joined()
        guard let first = words.first, Self.soundsLikeDot(first) else { return nil }
        var rest = sounds(heard)
        guard rest.first == "T" else { return nil }
        rest.removeFirst()
        // "docs", "tox": the dot's "t" heard as "ks".
        if rest.count >= 2, rest[0] == "K", rest[1] == "S" { rest.removeFirst() }
        let target = sounds(ext)
        guard target.count >= 2, rest.count >= 2, rest.prefix(2) == target.prefix(2) else { return nil }
        let off = halfDistance(Array(rest.dropFirst(2)), Array(target.dropFirst(2)))
        guard off <= 3 else { return nil }
        return 1 + (off + 1) / 2
    }

    /// Whether `word` starts like "dot": "d", "t" or "th", a vowel, then a stop ("dots", "docs",
    /// "tox", "that's"). "does" and "the" don't.
    static func soundsLikeDot(_ word: String) -> Bool {
        var rest = Substring(word.lowercased())
        if rest.hasPrefix("th") {
            rest = rest.dropFirst(2)
        } else if rest.first == "d" || rest.first == "t" {
            rest = rest.dropFirst()
        } else {
            return false
        }
        let vowels = rest.prefix(while: { "aeiou".contains($0) })
        guard !vowels.isEmpty, let stop = rest.dropFirst(vowels.count).first else { return false }
        return "tdkcgx".contains(stop)
    }

    /// A miss allowed in a file's stem only when the extension was heard right: the same
    /// consonants in a short word ("hop" for "app"), or the last sound dropped ("mode" for
    /// "model"). Each costs more than an ordinary near miss.
    static func looseMiss(_ heard: String, _ said: String) -> Int? {
        guard heard.count >= 2, said.count >= 2, heard != said else { return nil }
        let sound = sounds(said)
        if heard.count <= 4 || said.count <= 4, !sound.isEmpty, sounds(heard) == sound { return 2 }
        if heard.count >= 4, said.hasPrefix(heard), said.count == heard.count + 1 { return 2 }
        return nil
    }

    /// A word's consonant sounds, in coarse classes: "dotswift" and "dots wift" are both
    /// T S W F T. Vowels, "h" and "y" are left out; a class twice in a row is once.
    static func sounds(_ word: String) -> [Character] {
        var text = word.lowercased().filter(\.isLetter)
        for (from, to) in [
            ("th", "t"), ("ph", "f"), ("wh", "w"), ("ck", "k"), ("ch", "j"), ("sh", "s"), ("x", "ks"), ("qu", "kw"),
            ("dg", "j"),
        ] {
            // Few words hold both letters: skip Foundation's slow search in the rest.
            guard from.utf8.allSatisfy(text.utf8.contains) else { continue }
            text = text.replacingOccurrences(of: from, with: to)
        }
        var out: [Character] = []
        for character in text {
            let sound: Character? =
                switch character {
                case "d", "t": "T"
                case "k", "c", "g", "q": "K"
                case "s", "z": "S"
                case "f", "v": "F"
                case "p", "b": "P"
                case "m", "n": "N"
                case "l", "r": "R"
                case "w": "W"
                case "j": "J"
                default: nil
                }
            guard let sound, out.last != sound else { continue }
            out.append(sound)
        }
        return out
    }

    /// Edit distance between two sound strings in half steps: "t" for "k" or "p" for "f" is
    /// half a step, an "r" or "l" gained or lost is half (vowels with an r: "work"), the rest one.
    static func halfDistance(_ a: [Character], _ b: [Character]) -> Int {
        func substitution(_ x: Character, _ y: Character) -> Int {
            if x == y { return 0 }
            let pair = Set([x, y])
            return pair == ["T", "K"] || pair == ["P", "F"] ? 1 : 2
        }
        func gap(_ x: Character) -> Int { x == "R" ? 1 : 2 }
        var previous = [0]
        for y in b { previous.append(previous.last! + gap(y)) }
        for x in a {
            var row = [previous[0] + gap(x)]
            for (j, y) in b.enumerated() {
                row.append(min(previous[j] + substitution(x, y), previous[j + 1] + gap(x), row[j] + gap(y)))
            }
            previous = row
        }
        return previous[b.count]
    }

    /// "HopModal" → ["Hop", "Modal"]: a name joined at its capitals.
    static func camelParts(_ word: String) -> [String] {
        var parts: [String] = []
        var current = ""
        for character in word {
            if character.isUppercase, let last = current.last, last.isLowercase {
                parts.append(current)
                current = ""
            }
            current.append(character)
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }
}
