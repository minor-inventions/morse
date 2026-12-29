import Foundation

/// "Take notes on this meeting", said or typed to the assistant. It must be the whole request: "take
/// notes on this PDF" and "take meeting notes and email them" are for the assistant.
public enum MeetingOrder: Equatable, Sendable {
    case start, stop

    /// `recording` allows "stop recording", which could otherwise be meant for another app.
    public init?(_ request: String, recording: Bool) {
        var text = request.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split { $0.isWhitespace || ",.!?".contains($0) }.joined(separator: " ")
        for polite in ["hey morse ", "morse ", "please ", "can you ", "could you ", "please "]
        where text.hasPrefix(polite) {
            text.removeFirst(polite.count)
        }
        for tail in [" please", " now", " for me"] where text.hasSuffix(tail) { text.removeLast(tail.count) }
        if text.wholeMatch(of: Phrases.takeNotes) != nil || text.wholeMatch(of: Phrases.record) != nil {
            self = .start
        } else if text.wholeMatch(of: Phrases.stopNotes) != nil
            || recording && text.wholeMatch(of: Phrases.stopRecording) != nil
        {
            self = .stop
        } else {
            return nil
        }
    }
}

/// Compiled once. A `Regex` never changes, so threads can share it.
private enum Phrases {
    nonisolated(unsafe) static let takeNotes =
        /(?:take|start|start taking|begin taking) (?:some )?(?:(?:meeting|call) )?notes(?: (?:on|for|in|of|during) (?:this|the|my) (?:meeting|call|zoom|zoom call|zoom meeting|google meet|meet|teams call|teams meeting|huddle|webinar|interview|conversation))?/
    nonisolated(unsafe) static let record =
        /(?:record|transcribe|start recording|start transcribing) (?:this|the|my) (?:meeting|call|zoom call|zoom meeting|google meet|teams call|teams meeting|huddle|webinar|interview|conversation)/
    nonisolated(unsafe) static let stopNotes =
        /(?:stop|end|finish) (?:taking )?(?:the |my )?(?:(?:meeting|call) )?notes(?: (?:on|for|in|of) (?:this|the|my) (?:meeting|call))?/
    nonisolated(unsafe) static let stopRecording =
        /(?:stop|end|finish) (?:the )?(?:recording|transcribing)(?: (?:this|the|my) (?:meeting|call))?/
}
