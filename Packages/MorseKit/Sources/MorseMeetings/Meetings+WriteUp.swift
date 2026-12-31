import Foundation
import MorseModels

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
        let before = queue
        queue = Task { [weak self] in
            await before?.value
            await closing?.value
            await self?.writeUp(id)
            self?.settleNotice(id)
        }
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

    /// Tries a recording again, or writes the notes again.
    public func retry(_ id: Meeting.ID) {
        problem = nil
        guard writing == nil, let meeting = all.first(where: { $0.id == id }) else { return }
        if meeting.stage == .recorded { return write(id) }
        queue = Task { [weak self] in
            self?.writing = id
            await self?.addNotes(to: id)
            self?.writing = nil
        }
    }

    private func addNotes(to id: Meeting.ID) async {
        guard let said = all.first(where: { $0.id == id })?.transcript, !said.isEmpty else { return }
        for engine in engines() {
            do {
                guard let written = try await MeetingNotes(engine: engine).write(said) else { continue }
                guard var meeting = all.first(where: { $0.id == id }) else { return }
                meeting.notes = written.notes
                if let title = written.title { meeting.title = title }
                try library.folder(id).save(meeting)
                replace(meeting)
                return
            } catch {
                // The kind and code only: a model's own message can quote the call.
                let kind = String(describing: type(of: error))
                let code = (error as NSError).code
                log.error("couldn't write notes: \(kind, privacy: .public) \(code, privacy: .public)")
            }
        }
    }

    private func replace(_ meeting: Meeting) {
        if let index = all.firstIndex(where: { $0.id == meeting.id }) { all[index] = meeting }
    }
}
