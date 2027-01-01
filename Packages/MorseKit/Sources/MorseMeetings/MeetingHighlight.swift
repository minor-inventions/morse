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
        if let index = marks.lastIndex(where: { $0.time == time }) {
            if action == 1 {
                if !marks[index].note.isEmpty { marks[index].note += "\n" }
                marks[index].note += text
            } else {
                marks[index].emphasis = strength
            }
            return marks[index]
        }
        let mark = MeetingHighlight(time: time, note: text, emphasis: strength)
        marks.insert(mark, at: marks.firstIndex { $0.time > time } ?? marks.endIndex)
        return mark
    }
}
