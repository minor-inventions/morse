import Foundation

/// Something said in a meeting. Times are seconds from the start of the recording.
public struct Said: Codable, Equatable, Sendable {
    public let start: Double
    public let end: Double
    /// "You", a name the meeting app showed, or "Them".
    public var speaker: String
    public var text: String

    public init(start: Double, end: Double, speaker: String, text: String) {
        (self.start, self.end, self.speaker, self.text) = (start, end, speaker, text)
    }
}

enum MeetingTranscript {
    static let you = "You", them = "Them"
    /// Without headphones the mic hears the call too. How far apart the two copies can be, and how
    /// many of a line's words must be in the other to be one.
    private static let echoWindow = 1.5
    private static let echoShare = 0.6

    /// Puts both sides in order, names the other side where it's clear, and joins a speaker's lines.
    static func merge(mic: [Said], call: [Said], who: SpeakerTimeline) -> [Said] {
        let named = call.map { line in
            var line = line
            line.speaker = who.speaker(from: line.start, to: line.end) ?? them
            return line
        }
        let mine = mic.filter { who.place(from: $0.start, to: $0.end) == .call && !isEcho($0, of: call) }
        return joined(named + mine)
    }

    /// The notes the user said to themselves while muted.
    static func asides(mic: [Said], call: [Said], who: SpeakerTimeline) -> [Said] {
        joined(mic.filter { who.place(from: $0.start, to: $0.end) == .note && !isEcho($0, of: call, evenShort: true) })
    }

    private static func joined(_ all: [Said]) -> [Said] {
        var lines: [Said] = []
        for line in all.sorted(by: { $0.start < $1.start }) where !line.text.isEmpty {
            if let last = lines.last, last.speaker == line.speaker, line.start - last.end < 2,
                line.end - last.start < 60
            {
                lines[lines.count - 1] = Said(
                    start: last.start, end: max(last.end, line.end), speaker: last.speaker,
                    text: last.text + " " + line.text)
            } else {
                lines.append(line)
            }
        }
        return lines
    }

    static func isEcho(_ line: Said, of call: [Said], evenShort: Bool = false) -> Bool {
        let words = words(line.text)
        guard !words.isEmpty else { return true }
        var heard: [String: Int] = [:]
        for other in call where other.start <= line.end + echoWindow && other.end >= line.start - echoWindow {
            for word in self.words(other.text) { heard[word, default: 0] += 1 }
        }
        // "Yeah" is on both sides of every call. Too short to tell, so it stays.
        guard words.count >= 3 || evenShort else { return false }
        var shared = 0
        for word in words where heard[word, default: 0] > 0 {
            heard[word]! -= 1
            shared += 1
        }
        return Double(shared) >= echoShare * Double(words.count)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }
}
