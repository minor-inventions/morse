import Foundation
import MorseText
import Observation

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
@Observable
public final class MeetingPrints {
    private struct Made {
        let meeting: Meeting
        /// Nil if it couldn't be made. Not tried again until the meeting changes or the model is back.
        let print: [UInt8]?

        func fits(_ other: Meeting) -> Bool { meeting.says(other) }
    }

    /// Goes up when the model comes or goes, or what's kept is cleared: a search begun before that is over.
    public private(set) var revision = 0
    /// Some are on disk, for **Clear index…** to delete.
    public private(set) var kept: Bool
    @ObservationIgnored private let library: MeetingLibrary
    @ObservationIgnored private(set) var encoder: MeetingEncoder?
    @ObservationIgnored private var meetings: [Meeting] = []
    @ObservationIgnored private var waiting: Set<Meeting.ID> = []
    @ObservationIgnored private var made: [Meeting.ID: Made] = [:]
    @ObservationIgnored private var reading: Meeting?
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    init(library: MeetingLibrary) {
        self.library = library
        kept = library.hasPrints
    }

    /// Nil while there's no model, or search is off. What's saved stays for when it's back.
    func use(_ encoder: MeetingEncoder?) {
        stop()
        made = [:]
        self.encoder = encoder
        revision += 1
        next()
    }

    /// Those `waiting` are still being written up, so they're read once that's over.
    func use(_ meetings: [Meeting], waiting: Set<Meeting.ID> = []) {
        (self.meetings, self.waiting) = (meetings, waiting)
        let ids = Set(meetings.map(\.id))
        made = made.filter { ids.contains($0.key) }
        // Deleted, or written again: nobody wants the rest of it.
        if let reading, !meetings.contains(where: { $0.id == reading.id && $0.says(reading) }) { stop() }
        next()
    }

    /// Forgets them all, on disk too. Throws if any is still there.
    func clear() throws {
        use(nil as MeetingEncoder?)
        defer { kept = library.hasPrints }
        try library.deletePrints()
    }

    /// Nil for a meeting that has none yet.
    func prints(of meetings: [Meeting]) -> [[UInt8]?] {
        meetings.map { meeting in made[meeting.id].flatMap { $0.fits(meeting) ? $0.print : nil } }
    }

    private func stop() {
        work?.cancel()
        (work, reading) = (nil, nil)
    }

    private func next() {
        guard let encoder, work == nil else { return }
        guard
            let meeting = meetings.first(where: {
                $0.stage == .done && !$0.transcript.isEmpty && !waiting.contains($0.id) && made[$0.id]?.fits($0) != true
            })
        else { return }
        let folder = library.folder(meeting.id)
        reading = meeting
        work = Task { [weak self] in
            let found = await Task.detached(priority: .utility) { await Self.print(meeting, in: folder, encoder) }
                .cancelled()
            // Saved here, where meetings are deleted and prints cleared, so it can't come after either.
            guard !Task.isCancelled, let self else { return }
            if let found, found.new {
                // Without room on disk, this one lasts until Morse quits.
                try? folder.save(print: found.print)
                kept = true
            }
            made[meeting.id] = Made(meeting: meeting, print: found?.print)
            (work, reading) = (nil, nil)
            self.next()
        }
    }

    private nonisolated static func print(
        _ meeting: Meeting, in folder: MeetingFolder, _ encoder: MeetingEncoder
    ) async -> (print: [UInt8], new: Bool)? {
        let document = meeting.searched
        if let saved = folder.loadPrint(), document.fits(saved, model: encoder.model) { return (saved, false) }
        let passages = document.passages
        var numbers: [Float] = []
        do {
            for start in stride(from: 0, to: passages.count, by: 8) {
                try Task.checkCancellation()
                let rows = try await encoder.passages(Array(passages[start...].prefix(8)))
                for row in rows { numbers += row }
            }
            try Task.checkCancellation()
            return document.print(numbers, model: encoder.model).map { ($0, true) }
        } catch { return nil }
    }
}

extension MeetingLibrary {
    /// By folder, not by meeting: one whose record can't be read can still have a print.
    private var folders: [MeetingFolder] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.compactMap(UUID.init).map(folder)
    }

    var hasPrints: Bool { folders.contains(where: \.hasPrint) }

    /// Deletes what it can before it throws.
    func deletePrints() throws {
        var failure: (any Error)?
        for folder in folders where folder.hasPrint {
            do { try folder.deletePrint() } catch { failure = error }
        }
        if let failure { throw failure }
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
    /// Whether search would read the same in both.
    func says(_ other: Meeting) -> Bool {
        transcript == other.transcript && notes == other.notes
    }

    /// What search reads. Notes said while muted stay out, as they do from everything that gets shared.
    var searched: MeetingSearch.Document {
        .init(title: title, lines: transcript.map { ($0.speaker, $0.text) }, notes: notes ?? "")
    }
}
