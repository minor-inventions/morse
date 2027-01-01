import Foundation

/// Turning a finished recording into a transcript and notes.
extension Meetings {
    /// Writes up what a quit or a crash left. Call once a speech model is ready.
    public func resume() {
        for meeting in all {
            // A quit between saving the transcript and deleting the audio.
            if meeting.stage == .done { library.folder(meeting.id).deleteAudio() } else { write(meeting.id) }
        }
    }

    /// Writes meetings up one at a time, in order.
    func write(_ id: Meeting.ID, after closing: Task<Void, Never>? = nil) {
        guard pending[id] == nil else { return }
        let before = queue
        let turn = Task { [weak self] in
            await before?.value
            await closing?.value
            await self?.takeTurn(id)
            self?.pending[id] = nil
        }
        pending[id] = turn
        queue = turn
    }

    /// Much can have changed while it waited.
    private func takeTurn(_ id: Meeting.ID) async {
        guard let meeting = all.first(where: { $0.id == id }) else { return }
        if meeting.stage == .recorded {
            await writeUp(id)
        } else if meeting.notes == nil {
            writing = id
            await addNotes(to: id)
            writing = nil
        }
        settleNotice(id)
    }

    func settleNotice(_ id: Meeting.ID) {
        guard notice?.meeting == id, let meeting = all.first(where: { $0.id == id }) else { return }
        notice?.state = meeting.stage == .done ? .ready : .failed
    }

    func writeUp(_ id: Meeting.ID) async {
        guard var meeting = all.first(where: { $0.id == id }), meeting.stage == .recorded else { return }
        writing = id
        defer { writing = nil }
        let folder = library.folder(id)
        do {
            let writer = MeetingWriter(transcribe: try await transcriber())
            let who = meeting.timeline
            meeting.people = who.people
            let written = try await Task.detached(priority: .utility) {
                try await writer.transcript(of: folder, who: who)
            }.value
            guard all.contains(where: { $0.id == id }) else { return }
            meeting.transcript = written.said
            meeting.asides = written.asides
            meeting.resolveHighlights()
            meeting.stage = .done
            try folder.save(meeting)
            folder.deleteAudio()
            replace(meeting)
        } catch {
            // Deleted while it was being written up.
            guard all.contains(where: { $0.id == id }) else { return }
            log.error("couldn't write up a meeting: \(error.localizedDescription, privacy: .public)")
            problem = "Morse couldn’t transcribe a meeting. The recording is still here, so you can try again."
            return
        }
        await addNotes(to: id)
    }

    /// Whether there's something to try again, and nothing already on it.
    public func canRetry(_ meeting: Meeting) -> Bool {
        guard pending[meeting.id] == nil, rewriting[meeting.id] == nil else { return false }
        return meeting.stage == .recorded
            || meeting.notes == nil && !meeting.transcript.isEmpty && canWriteNotes(meeting)
    }

    /// Tries a recording again, or the notes it didn't get, once the meetings before it are done.
    public func retry(_ id: Meeting.ID) {
        guard let meeting = all.first(where: { $0.id == id }), canRetry(meeting) else { return }
        problem = nil
        rewriteProblem[id] = nil
        write(id)
    }

    func addNotes(to id: Meeting.ID) async {
        guard let meeting = all.first(where: { $0.id == id }), !meeting.transcript.isEmpty else { return }
        // Deleting a meeting stops the rest of it going out.
        let wanted: NotesWriter.Wanted = { [weak self] in self?.all.contains { $0.id == id } == true }
        var fallback: Meeting.Fallback?
        for writer in writers(meeting.grant) where wanted() {
            do {
                guard
                    let written = try await MeetingNotes(writer: writer, wanted: wanted).write(
                        meeting.transcript, highlights: meeting.highlights)
                else { continue }
                return try keep(written, by: writer, instead: fallback, for: id)
            } catch {
                log(error)
                if writer.provider != nil { fallback = .init(from: writer, error) }
            }
        }
        guard let fallback, var meeting = all.first(where: { $0.id == id }), meeting.notes == nil else { return }
        meeting.fallback = fallback
        do {
            try library.folder(id).save(meeting)
            replace(meeting)
        } catch { log(error) }
    }

    func keep(
        _ written: MeetingNotes.Written, by writer: NotesWriter, instead fallback: Meeting.Fallback? = nil,
        for id: Meeting.ID
    ) throws {
        // Deleted while its notes were being written.
        guard var meeting = all.first(where: { $0.id == id }) else { return }
        meeting.notes = written.notes
        if let title = written.title { meeting.title = title }
        meeting.writtenBy = writer.name
        meeting.fallback = fallback
        try library.folder(id).save(meeting)
        replace(meeting)
    }

    /// The kind and code only: a model's own message can quote the call.
    func log(_ error: any Error) {
        let kind = String(describing: type(of: error))
        let code = (error as NSError).code
        log.error("couldn't write notes: \(kind, privacy: .public) \(code, privacy: .public)")
    }

    func replace(_ meeting: Meeting) {
        if let index = all.firstIndex(where: { $0.id == meeting.id }) { all[index] = meeting }
    }
}
