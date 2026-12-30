import Foundation

/// Roughly how a name sounds in English, to tell another spelling of it from another name: "Sara" and "Sarah"
/// match, "Kate" and "Nate" don't. Where it's unsure the two differ.
struct NameSound: Equatable {
    let sounds: String
    var consonants: String { sounds.filter { !Self.vowelSounds.contains($0) } }
    var vowels: String { sounds.filter { Self.vowelSounds.contains($0) } }

    private static let vowelSounds: Set<Character> = ["a", "e", "i", "o", "u", "E", "O"]

    init(_ name: String) {
        var text = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        for (spelled, sound) in [
            ("ph", "f"), ("th", "&"), ("ck", "k"), ("chr", "kr"), ("sch", "$"), ("sh", "$"), ("ch", "%"),
            ("ce", "se"), ("ci", "si"), ("cy", "sy"), ("c", "k"), ("q", "k"), ("x", "ks"), ("v", "f"),
        ] { text = text.replacing(spelled, with: sound) }

        var sounds = ""
        var rest = Substring(text)
        while let next = rest.first {
            let atStart = sounds.isEmpty
            let run = rest.prefix { "aeiouy".contains($0) }
            if run.isEmpty || atStart && next == "y" {
                rest.removeFirst()
                // Silent after a vowel ("Sarah", "John") and in "Rhys". "h" between vowels is heard.
                let silent = next == "h" && !atStart && rest.first.map { !"aeiouy".contains($0) } != false
                if !silent, sounds.last != next { sounds.append(next) }
                continue
            }
            rest = rest.dropFirst(run.count)
            // "Anne", "Clarke": silent after two consonants. "Jane" isn't "Jan".
            if run == "e", rest.isEmpty, text.dropLast().suffix(2).allSatisfy({ !"aeiouy".contains($0) }) { continue }
            sounds += Self.vowel(String(run))
        }
        self.sounds = sounds
    }

    private static func vowel(_ run: String) -> String {
        switch run {
        case "ee", "ea", "ie", "y", "ey", "i", "ii": "i"
        case "ai", "ay", "ae", "ei": "E"
        case "oa", "oe": "O"
        case "oo", "ou", "ue", "u": "u"
        default: run.replacing("y", with: "i")
        }
    }
}
