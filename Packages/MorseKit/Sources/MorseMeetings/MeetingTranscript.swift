import Foundation
import MorseText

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

    /// Puts both sides in order, names the other side where it's clear, and joins a speaker's lines.
    static func merge(mic: [Said], call: [Said], who: SpeakerTimeline) -> [Said] {
        let named = call.map { line in
            var line = line
            line.speaker = who.speaker(from: line.start, to: line.end) ?? them
            return line
        }
        return together(call: named, mic: mic.filter { who.place(from: $0.start, to: $0.end) == .call })
    }

    /// The notes the user said to themselves while muted.
    static func asides(mic: [Said], call: [Said], who: SpeakerTimeline) -> [Said] {
        together(call: call, mic: mic.filter { who.place(from: $0.start, to: $0.end) == .note }, alone: true)
    }

    private static func together(call: [Said], mic: [Said], alone: Bool = false) -> [Said] {
        func items(_ side: [Said]) -> [CallLines.Item] {
            side.map { .init(start: $0.start, end: $0.end, speaker: $0.speaker, text: $0.text) }
        }
        let all = call + mic
        return CallLines.together(call: items(call), mic: items(mic), alone: alone).map { line in
            let parts = line.map { all[$0] }
            return Said(
                start: parts[0].start, end: parts.map(\.end).max()!, speaker: parts[0].speaker,
                text: parts.map(\.text).joined(separator: " "))
        }
    }
}
