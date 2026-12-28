/// Made-up dictations with replies a model might write: tidied, corrected, or slightly wrong,
/// so some pass `CleanupGate.keepsLocalContent` and some just miss. The same seed gives the same ones.
struct MadeUpReplies {
    private var state: UInt64
    /// Spread by another constant than `number` steps by, or neighbouring seeds would replay one sequence.
    init(seed: UInt64) { state = (seed &+ 1) &* 0xD1B5_4A32_D192_ED03 }

    static let plain = """
        we need to ship it today the build is green call Maya about lunch send the file don't delete it not yet no I \
        think that had had is is so yeah you know like really make it it's never mind the gap and yeah i mean it \
        with without to of at from three 3 3:30 twenty five 25 3,000 1st eighty eighty AppModel.swift --dry-run user_id \
        CI/CD items[1] café naïve Zoë İstanbul Straße 東京 नमस्ते हिन्दी 👍🏽 👩‍👩‍👧 re-run o'clock users' don’t “quoted words” \
        Priya New York Paris wait sorry actually he she we're
        """.split(separator: " ").map(String.init)
    static let fillers = [
        "um", "uh,", "you know,", ", you know,", "like,", ", like,", "basically", "uh-huh", "wor-", "so yeah",
    ]
    static let cues = [
        ", no,", " no", ". No,", ", no, I mean", ", I mean", " I mean", ", sorry,", " actually", ", wait, make it",
        ", make that", ", or rather", ". Scratch that,", ", scratch that.", ". Scratch that. ", ". Never mind,",
        ", never mind,", ". Strike that,", ", no, it's", " wait", ", correction,", ", we", ", I",
    ]
    static let ends = [",", ".", "?", "!", ";", " -", "…", ".\n", ",\u{301}", " \u{93F}", "-", "'"]

    mutating func number(_ limit: Int) -> Int {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return Int((mixed ^ (mixed >> 31)) % UInt64(max(1, limit)))
    }
    mutating func chance(_ one: Int) -> Bool { number(one) == 0 }
    private mutating func pick(_ list: [String]) -> String { list[number(list.count)] }

    private mutating func phrase(_ limit: Int) -> [String] {
        (0..<number(limit) + 1).map { _ in pick(Self.plain) + (chance(6) ? pick(Self.ends) : "") }
    }

    /// The same words as a speaker leaves them: fillers and repeats added.
    private mutating func spoken(_ words: [String]) -> String {
        var result: [String] = []
        for index in words.indices {
            if chance(9) { result.append(pick(Self.fillers)) }
            if chance(12) { result += words[index...].prefix(number(4) + 1) }
            result.append(words[index])
        }
        return result.joined(separator: " ")
    }

    private var parts: (before: [String], old: [String], new: [String])?

    mutating func next() -> (said: String, reply: String, corrected: Bool) {
        let before = phrase(chance(4) ? 40 : 10)
        let corrects = chance(2)
        guard corrects else {
            parts = (before, [], [])
            let said = spoken(before)
            return (said, reply(to: said), false)
        }
        let old = phrase(3)
        // Often the same frame with one thing changed ("at 3, no, at 4").
        var new = chance(2) ? old : phrase(3)
        new[number(new.count)] = pick(Self.plain)
        new += chance(2) ? phrase(8) : []
        parts = (before, old, new)
        let said = spoken(before + old) + pick(Self.cues) + " " + spoken(new)
        return (said, reply(to: said), true)
    }

    /// What a model might write for the last dictation made.
    mutating func reply(to said: String) -> String {
        guard let parts else { return said }
        var words = parts.before + parts.new
        switch number(8) {
        case 0: words = said.split(separator: " ").map(String.init)
        case 1: words = Array(parts.before.prefix(number(parts.before.count + 1))) + parts.new
        case 2: words = parts.before + parts.old
        default: break
        }
        if chance(3) { words = [spoken(words)] }
        for _ in 0..<(chance(2) ? 0 : number(2) + 1) where !words.isEmpty {
            let index = number(words.count)
            switch number(6) {
            case 0: words.remove(at: index)
            case 1: words.insert(pick(Self.plain), at: index)
            case 2: words[index] = pick(Self.plain)
            case 3: words.swapAt(index, number(words.count))
            case 4: words[index] += pick(Self.ends)
            default: words[index] = words[index].uppercased()
            }
        }
        return (chance(6) ? pick([" ", "\n", "\r\n", " \u{93F}"]) : "") + words.joined(separator: " ")
            + (chance(2) ? pick([".", " ", "\n", "?", " \u{301}"]) : "")
    }

    /// `text` cut anywhere, inside words and characters too.
    mutating func pieces(of text: String) -> [String] {
        var result: [String] = []
        var rest = Array(text.unicodeScalars)[...]
        while !rest.isEmpty {
            let size = number(7) + 1
            var piece = String.UnicodeScalarView()
            piece.append(contentsOf: rest.prefix(size))
            result.append(String(piece))
            rest = rest.dropFirst(size)
        }
        return result
    }
}
