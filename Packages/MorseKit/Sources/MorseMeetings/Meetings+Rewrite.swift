import Foundation

/// Writing a finished meeting's notes again, with a model the user names for that one meeting.
extension Meetings {
    /// Only `writer` tries. Until it finishes, and if it can't, the notes and title stay as they are.
    @discardableResult
    public func rewrite(_ id: Meeting.ID, with writer: NotesWriter) -> Task<Void, Never>? {
        guard writing != id, let meeting = all.first(where: { $0.id == id }), meeting.stage == .done,
            !meeting.transcript.isEmpty
        else { return nil }
        cancelRewrite(id)
        let draft = UUID()
        drafts[id] = draft
        rewriting[id] = writer.name
        rewriteProblem[id] = nil
        let task = Task { [weak self] in
            let result: Result<MeetingNotes.Written?, any Error>
            do {
                result = .success(try await MeetingNotes(writer: writer).write(meeting.transcript))
            } catch {
                result = .failure(error)
            }
            // Cancelled, deleted, or asked of another model since.
            guard let self, drafts[id] == draft else { return }
            finishRewrite(id)
            do {
                guard let written = try result.get() else { throw CocoaError(.featureUnsupported) }
                try keep(written, by: writer, for: id)
            } catch {
                log(error)
                let why = writer.excuse?(error) ?? "something went wrong"
                rewriteProblem[id] = Meeting.Fallback(from: writer.name, why: why).sentence
            }
        }
        rewrites[id] = task
        return task
    }

    public func cancelRewrite(_ id: Meeting.ID) {
        guard rewrites[id] != nil else { return }
        rewrites[id]?.cancel()
        finishRewrite(id)
    }

    private func finishRewrite(_ id: Meeting.ID) {
        rewrites[id] = nil
        rewriting[id] = nil
        drafts[id] = nil
    }
}
