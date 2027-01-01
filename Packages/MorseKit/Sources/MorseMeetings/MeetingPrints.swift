import Foundation
import MorseText

/// The model that finds meetings by what was meant. It runs on this Mac.
public struct MeetingEncoder: Sendable {
    let model: String
    let passages: @Sendable ([String]) async throws -> [[Float]]
    let question: @Sendable (String) async throws -> [Float]

    public init(
        model: String, passages: @escaping @Sendable ([String]) async throws -> [[Float]],
        question: @escaping @Sendable (String) async throws -> [Float]
    ) {
        (self.model, self.passages, self.question) = (model, passages, question)
    }
}

/// Makes each finished meeting's print, one at a time in the background, and keeps it in the meeting's own folder,
/// so it goes when the meeting does. What's in one is decided in Core (meaning.blood).
@MainActor
public final class MeetingPrints {
    private struct Made {
        let transcript: [Said]
        let notes: String?
        /// Nil if it couldn't be made. Not tried again until the meeting changes or the model is back.
        let print: [UInt8]?

        func fits(_ meeting: Meeting) -> Bool { transcript == meeting.transcript && notes == meeting.notes }
    }

    private let library: MeetingLibrary
    private(set) var encoder: MeetingEncoder?
    private var meetings: [Meeting] = []
    private var made: [Meeting.ID: Made] = [:]
    private(set) var work: Task<Void, Never>?

    init(library: MeetingLibrary) { self.library = library }

    /// Nil while there's no model, or search is off. What's saved stays for when it's back.
    func use(_ encoder: MeetingEncoder?) {
        work?.cancel()
        work = nil
        made = [:]
        self.encoder = encoder
        next()
    }

    func use(_ meetings: [Meeting]) {
        self.meetings = meetings
        next()
    }

    /// Forgets them all, on disk too.
    func clear() {
        use(nil as MeetingEncoder?)
        for meeting in meetings { library.folder(meeting.id).deletePrint() }
    }

    /// Nil for a meeting that has none yet.
    func prints(of meetings: [Meeting]) -> [[UInt8]?] {
        meetings.map { meeting in made[meeting.id].flatMap { $0.fits(meeting) ? $0.print : nil } }
    }

    private func next() {
        guard let encoder, work == nil else { return }
        guard
            let meeting = meetings.first(where: {
                $0.stage == .done && !$0.transcript.isEmpty && made[$0.id]?.fits($0) != true
            })
        else { return }
        let folder = library.folder(meeting.id)
        work = Task { [weak self] in
            let print = await Task.detached(priority: .utility) { await Self.print(meeting, in: folder, encoder) }
                .cancelled()
            guard !Task.isCancelled, let self else { return }
            made[meeting.id] = Made(transcript: meeting.transcript, notes: meeting.notes, print: print)
            work = nil
            self.next()
        }
    }

    private nonisolated static func print(
        _ meeting: Meeting, in folder: MeetingFolder, _ encoder: MeetingEncoder
    ) async -> [UInt8]? {
        let document = meeting.searched
        if let saved = folder.loadPrint(), document.fits(saved, model: encoder.model) { return saved }
        let passages = document.passages
        var numbers: [Float] = []
        do {
            for start in stride(from: 0, to: passages.count, by: 8) {
                try Task.checkCancellation()
                let rows = try await encoder.passages(Array(passages[start...].prefix(8)))
                for row in rows { numbers += row }
            }
            try Task.checkCancellation()
            guard let print = document.print(numbers, model: encoder.model) else { return nil }
            // Deleted meanwhile, its folder is gone and nothing is written. Without room on disk, this one lasts
            // until Morse quits.
            try? folder.save(print: print)
            return print
        } catch { return nil }
    }
}

extension Task where Failure == Never {
    /// Its value, passing on a cancellation.
    fileprivate func cancelled() async -> Success {
        await withTaskCancellationHandler {
            await value
        } onCancel: {
            cancel()
        }
    }
}

extension Meeting {
    /// What search reads. Notes said while muted stay out, as they do from everything that gets shared.
    var searched: MeetingSearch.Document {
        .init(title: title, lines: transcript.map { ($0.speaker, $0.text) }, notes: notes ?? "")
    }
}
