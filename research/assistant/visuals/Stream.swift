import Foundation

/// An answer as the brain wrote it, cut the way Morse would: fenced blocks (```mermaid,
/// ```svg) and `[[tags]]` come out, what's left is cut into sentences, and each tag belongs
/// to the sentence of the first word written after it (as `MarkedSentences` does for marks).
/// Offsets are in characters, so each piece can be timed against when the stream delivered it.
struct Answer {
    struct Tag {
        var body: String
        /// Character offset where its `]]` ended.
        var end: Int
    }
    struct Sentence {
        var text: String
        var tags: [Tag]
        /// Character offset where the sentence was whole.
        var end: Int
    }
    struct Block {
        var language: String
        var body: String
        /// Where ``` opened, and where its closing ``` ended (nil if it never closed).
        var start: Int
        var end: Int?
    }

    var sentences: [Sentence] = []
    var blocks: [Block] = []
    /// Tags after the last word: drawn at the end.
    var trailing: [Tag] = []
    /// `[[` that never made a tag (no `]]` on the line, or too long).
    var brokenTags = 0
    /// Morse's parser forgives two common slips (set LENIENT=0 to score strictly).
    nonisolated(unsafe) static var lenient = ProcessInfo.processInfo.environment["LENIENT"] != "0"

    /// Speakable text that still holds markup: what the voice would read out.
    var leaks: [String] {
        sentences.map(\.text).filter { s in
            ["```", "<svg", "</", "-->", "[[", "]]", "{", "viewBox", "flowchart"].contains { s.contains($0) }
        }
    }

    init(_ text: String) {
        let chars = Array(text)
        var i = 0
        var current = ""
        var currentTags: [Tag] = []
        var waiting: [Tag] = []
        func endSentence(at offset: Int) {
            let tidy = current.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if tidy.contains(where: { $0.isLetter || $0.isNumber }) {
                sentences.append(Sentence(text: tidy, tags: currentTags, end: offset))
                currentTags = []
            }
            current = ""
        }
        while i < chars.count {
            // A fenced block.
            if chars[i] == "`", i + 2 < chars.count, chars[i + 1] == "`", chars[i + 2] == "`" {
                endSentence(at: i)
                var j = i + 3
                var language = ""
                while j < chars.count, !chars[j].isNewline { language.append(chars[j]); j += 1 }
                var body = ""
                var end: Int?
                let svg = language.lowercased().contains("svg")
                while j < chars.count {
                    if chars[j] == "`", j + 2 < chars.count, chars[j + 1] == "`", chars[j + 2] == "`" {
                        end = j + 3
                        break
                    }
                    body.append(chars[j])
                    j += 1
                    // Lenient: an SVG ends at </svg>, fence or not (models forget the fence).
                    if Answer.lenient, svg, body.hasSuffix("</svg>") {
                        var k = j
                        while k < chars.count, chars[k].isWhitespace { k += 1 }
                        if k + 2 < chars.count, chars[k] == "`", chars[k + 1] == "`", chars[k + 2] == "`" { k += 3 }
                        end = k
                        break
                    }
                }
                if Answer.lenient {
                    // Lenient: tags written inside a block are taken out of it.
                    body = body.replacingOccurrences(of: #"\[\[[^\]\n]*\]\]"#, with: "", options: .regularExpression)
                }
                blocks.append(
                    Block(
                        language: language.trimmingCharacters(in: .whitespaces).lowercased(), body: body, start: i,
                        end: end))
                i = end ?? chars.count
                continue
            }
            // A tag.
            if chars[i] == "[", i + 1 < chars.count, chars[i + 1] == "[" {
                var j = i + 2
                var body = ""
                var closed = false
                while j < chars.count, !chars[j].isNewline, body.count <= 160 {
                    if chars[j] == "]", j + 1 < chars.count, chars[j + 1] == "]" {
                        closed = true
                        break
                    }
                    body.append(chars[j])
                    j += 1
                }
                if closed {
                    waiting.append(Tag(body: body.trimmingCharacters(in: .whitespaces), end: j + 2))
                    i = j + 2
                } else {
                    brokenTags += 1
                    i = j
                }
                continue
            }
            let c = chars[i]
            current.append(c)
            if c.isLetter || c.isNumber {
                currentTags += waiting
                waiting = []
            }
            if ".!?".contains(c), i + 1 >= chars.count || chars[i + 1].isWhitespace {
                // "e.g." and "3.5" aren't ends; a sentence needs a few words.
                if current.split(separator: " ").count >= 3 { endSentence(at: i + 1) }
            }
            i += 1
        }
        endSentence(at: chars.count)
        if !currentTags.isEmpty {
            if sentences.isEmpty { trailing = currentTags } else { sentences[sentences.count - 1].tags += currentTags }
        }
        trailing += waiting
    }
}

/// Words, with "quoted words" kept as one and marked quoted (Mark.tokens in MorseOverlay).
func tokens(_ body: String) -> [(text: String, quoted: Bool)] {
    var tokens: [(text: String, quoted: Bool)] = []
    var current = ""
    var quoted = false
    for character in body {
        if character == "\"" || character == "“" || character == "”" {
            if quoted {
                tokens.append((current, true))
                current = ""
            } else if !current.isEmpty {
                tokens.append((current, false))
                current = ""
            }
            quoted.toggle()
        } else if character.isWhitespace, !quoted {
            if !current.isEmpty { tokens.append((current, false)) }
            current = ""
        } else {
            current.append(character)
        }
    }
    if quoted { return [] }
    if !current.isEmpty { tokens.append((current, false)) }
    return tokens
}

/// When each character of the answer arrived, from the generator's chunks.
struct Arrival {
    private var times: [Int] = []  // ms, per character

    init(chunks: [(ms: Int, text: String)]) {
        for chunk in chunks { times += Array(repeating: chunk.ms, count: chunk.text.count) }
    }

    /// A stand-in stream: the first characters after `first` ms, then `perSecond` a second.
    init(characters: Int, first: Int, perSecond: Double) {
        times = (0..<characters).map { first + Int(Double($0) / perSecond * 1000) }
    }

    func at(_ offset: Int) -> Int {
        guard !times.isEmpty else { return 0 }
        return times[min(max(offset - 1, 0), times.count - 1)]
    }
}

/// When each sentence is spoken: its voice is ready `voice` ms after the sentence is whole,
/// and it plays after the one before, at `perSecond` characters a second (Kokoro's pace).
struct Speech {
    var starts: [Int] = []
    var ends: [Int] = []

    init(_ answer: Answer, arrival: Arrival, voice: Int = 150, perSecond: Double = 15) {
        var last = 0
        for sentence in answer.sentences {
            let start = max(arrival.at(sentence.end) + voice, last)
            let end = start + Int(Double(sentence.text.count) / perSecond * 1000)
            starts.append(start)
            ends.append(end)
            last = end
        }
    }

    var first: Int? { starts.first }
    var over: Int { ends.last ?? 0 }
}
