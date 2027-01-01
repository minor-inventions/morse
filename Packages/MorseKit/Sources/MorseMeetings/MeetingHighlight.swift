import Foundation
import MorseTextCore

/// Stored only in the Mac's private meeting record. A transcript reference is optional even after write-up.
public struct MeetingHighlight: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let time: Double
    public var note: String
    public var emphasis: Double
    public var line: Int?

    public init(time: Double, note: String = "", emphasis: Double = 0.25, line: Int? = nil) {
        id = UUID()
        self.time = time
        self.note = note
        self.emphasis = emphasis
        self.line = line
    }
}

public enum HighlightEditor: UInt64, Sendable { case closed, quick, pad }

/// Swift bridge to Core's recording-relative clock. Private strings never cross the bridge.
struct HighlightSession {
    enum Event: UInt32 { case tap, quick, expand, shrink, hide, clear, typing, save, finish, voice }
    private var state = Array(repeating: UInt64(0), count: 7)
    var draft = ""
    var editor: HighlightEditor { HighlightEditor(rawValue: state[0]) ?? .closed }
    var draftTime: Double? { state[1] == 0 ? nil : Double(state[1] - 1) / 1000 }

    static func milliseconds(_ seconds: Double) -> UInt64 {
        UInt64(min(max(0, seconds), 1e12) * 1000)
    }

    static func target(at seconds: Double, spans: [UInt64]) -> Int? {
        let line = morse_text_highlight_line(milliseconds(seconds), spans, spans.count)
        return line == 0 ? nil : Int(line - 1)
    }

    static func weights(_ highlights: [MeetingHighlight], count: Int) -> [UInt64] {
        var pairs: [UInt64] = []
        for mark in highlights {
            guard let line = mark.line, (0..<count).contains(line), mark.emphasis.isFinite, mark.emphasis > 0 else {
                continue
            }
            pairs.append(UInt64(line + 1))
            pairs.append(UInt64((min(mark.emphasis, 1) * 1_000).rounded()))
        }
        guard !pairs.isEmpty else { return [] }
        var weights = Array(repeating: UInt64(0), count: count)
        _ = morse_text_highlight_weights(pairs, pairs.count, &weights, count)
        return weights.contains { $0 > 0 } ? weights : []
    }

    @discardableResult
    mutating func apply(_ event: Event, at seconds: Double, to marks: inout [MeetingHighlight]) -> MeetingHighlight? {
        let action = morse_text_highlight(event.rawValue, Self.milliseconds(seconds), &state, state.count)
        guard action != 0 else { return nil }
        let time = Double(state[5]) / 1000
        let strength = Double(state[6]) / 1000
        let text = action == 1 ? draft.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if action == 1 {
            draft = ""
            guard !text.isEmpty else { return nil }
        }
        let times = marks.map { UInt64(($0.time * 1000).rounded()) }
        let index = Int(morse_text_highlight_slot(times, times.count, state[5]))
        if index < marks.count, times[index] == state[5] {
            if action == 1 {
                if !marks[index].note.isEmpty { marks[index].note += "\n" }
                marks[index].note += text
            } else {
                marks[index].emphasis = strength
            }
            return marks[index]
        }
        let mark = MeetingHighlight(time: time, note: text, emphasis: strength)
        marks.insert(mark, at: index)
        return mark
    }
}
