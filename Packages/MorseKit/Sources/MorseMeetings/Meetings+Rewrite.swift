import Foundation
import MorseModelCore

/// Writing a finished meeting's notes again, with a model the user names for that one meeting.
extension Meetings {
    /// Only `writer` tries. Until it finishes, and if it can't, the notes and title stay as they are.
    @discardableResult
    public func rewrite(_ id: Meeting.ID, with writer: NotesWriter) -> Task<Void, Never>? {
        guard pending[id] == nil, let meeting = all.first(where: { $0.id == id }), meeting.stage == .done,
            !meeting.transcript.isEmpty
        else { return nil }
        cancelRewrite(id)
        rewriteProblem[id] = nil
        let task = Task { [weak self] in
            let result: Result<MeetingNotes.Written?, any Error>
            do {
                result = .success(
                    try await MeetingNotes(writer: writer).write(meeting.transcript, highlights: meeting.highlights))
            } catch {
                result = .failure(error)
            }
            // Cancelled, deleted, or asked of another model since.
            guard let self, !Task.isCancelled else { return }
            rewriting[id] = nil
            do {
                guard let written = try result.get() else { throw CleanupError.unusable }
                try keep(written, by: writer, for: id)
                rewroteWith[id] = writer
            } catch {
                log(error)
                rewriteProblem[id] = Meeting.Fallback(from: writer, error).sentence
            }
        }
        rewriting[id] = Rewrite(name: writer.name, task: task)
        return task
    }

    public func cancelRewrite(_ id: Meeting.ID) { rewriting.removeValue(forKey: id)?.task.cancel() }
}
