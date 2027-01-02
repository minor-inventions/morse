import Foundation

extension Meetings {
    public var highlightEditor: HighlightEditor { highlighter.editor }
    public var draftTime: Double? { highlighter.draftTime }
    public var highlightDraft: String {
        get { highlighter.draft }
        set {
            guard recording != nil, highlightEditor != .closed else { return }
            if newValue.isEmpty != highlighter.draft.isEmpty {
                highlightEvent(newValue.isEmpty ? .clear : .typing)
            }
            highlighter.draft = newValue
        }
    }

    public func highlight() { highlightEvent(.tap) }
    public func quickNote() { highlightEvent(noting ? .expand : .quick) }
    public func expandNotes() { highlightEvent(.expand) }
    public func shrinkNotes() { highlightEvent(.shrink) }
    public func hideNotes() {
        if highlightDraft.isEmpty { highlightEvent(.clear) }
        highlightEvent(.hide)
    }
    public func saveNote() {
        guard !highlightDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        highlightEvent(.save)
    }

    @discardableResult
    func highlightEvent(_ event: HighlightSession.Event) -> UUID? {
        guard let seconds = recordingTime, var marks = recording?.highlights else { return nil }
        let result = highlighter.apply(event, at: seconds, to: &marks)
        if event == .finish { highlighter = HighlightSession() }
        guard let result else { return nil }
        recording?.highlights = marks
        if event != .finish, event != .voice, saveProgress() {
            onHighlight?(result, event == .save)
        }
        return result.id
    }

    @discardableResult
    public func addHighlight(_ id: Meeting.ID, line: Int) -> Bool {
        updateHighlights(id) { meeting in
            guard meeting.transcript.indices.contains(line),
                !meeting.highlights.contains(where: { $0.line == line })
            else { return false }
            let time = meeting.transcript[line].start
            meeting.highlights.append(MeetingHighlight(time: time, line: line))
            meeting.highlights.sort { $0.time < $1.time }
            return true
        }
    }

    @discardableResult
    public func editHighlight(_ id: Meeting.ID, highlight: UUID, note: String, line: Int? = nil) -> Bool {
        updateHighlights(id) { meeting in
            guard let index = meeting.highlights.firstIndex(where: { $0.id == highlight }) else { return false }
            if let line {
                guard meeting.transcript.indices.contains(line) else { return false }
                meeting.highlights[index].line = line
            }
            meeting.highlights[index].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            return true
        }
    }

    @discardableResult
    public func removeHighlight(_ id: Meeting.ID, highlight: UUID) -> Bool {
        updateHighlights(id) { meeting in
            guard let index = meeting.highlights.firstIndex(where: { $0.id == highlight }) else { return false }
            meeting.highlights.remove(at: index)
            return true
        }
    }

    private func updateHighlights(_ id: Meeting.ID, edit: (inout Meeting) -> Bool) -> Bool {
        guard !isPending(id), rewriting[id] == nil, var meeting = all.first(where: { $0.id == id }), edit(&meeting)
        else { return false }
        do {
            try library.folder(id).saveRecord(meeting)
            replace(meeting)
            return true
        } catch {
            problem = "Morse couldn’t save that mark. Check your free disk space."
            return false
        }
    }
}
