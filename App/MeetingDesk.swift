import AppKit
import MorseCore
import MorseMeetings
import MorseModels
import MorseShell
import MorseSpeech
import SwiftUI

/// Meeting notes in the app: the notes themselves, and what the pill or the notch says about them.
@MainActor
final class MeetingDesk {
    let notes: Meetings
    private weak var model: AppModel?
    /// The latest state, open for a moment after it changes.
    private(set) var shown: Pill.Meet?
    private var closing: Task<Void, Never>?
    private var seen = Pill.Meet.Seen()
    /// Shows the Meetings page. Only a view can open a window, so `OpensSettings` sets it.
    var openPage: () -> Void = {}

    init(speech: SpeechModels, library: LocalLibrary, providers: ProviderSettings) {
        let root =
            AppDefaults.launch.acceptsInput
            ? AppIdentity.current.folder
            : FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        notes = Meetings(
            library: MeetingLibrary(root: root.appending(path: "Meetings")), defaults: AppDefaults.shared,
            transcriber: {
                let engine = try await speech.forMeeting(
                    ultraReady: library.ready.contains(.speech(.ultra)), ultraFailed: { await library.refresh() })
                return { try await engine.transcribe($0) }
            },
            grant: { providers.summary.grant }, writers: { providers.meetingWriters(grant: $0) })
    }

    /// A speech model loaded, at launch or later: look out for calls, and finish what a quit left.
    func ready() {
        guard AppDefaults.launch.acceptsInput, ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] != "1" else {
            return
        }
        notes.start()
        notes.resume()
    }

    func toggle() {
        if notes.recording != nil { return notes.stop() }
        Task { await notes.record() }
    }

    func note() { if notes.noting { notes.endNote() } else { notes.startNote() } }

    /// Opens a meeting, at a line of its transcript.
    func open(_ meeting: Meeting.ID, at line: Int?) {
        notes.show(meeting, line: line)
        openPage()
    }

    /// The pill or the notch shows meeting notes from now on.
    func show(in model: AppModel) {
        self.model = model
        model.pill.model.meet = { [weak self] in self?.act($0) }
        if AppDefaults.launch.acceptsInput { follow() }
    }

    private func act(_ action: Pill.MeetAction) {
        switch action {
        case .take: Task { await notes.record() }
        case .decline: notes.dismissOffer()
        case .stop: notes.stop()
        case .addNote: notes.startNote()
        case .endNote: notes.endNote()
        case .dismiss: dismiss()
        case .open:
            notes.shown = notes.notice?.meeting
            dismiss()
            openPage()
        }
    }

    private func dismiss() {
        notes.dismissNotice()
        notes.dismissProblem()
    }

    private func follow() {
        withObservationTracking {
            update(Pill.Meet.State(notes))
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    private func update(_ state: Pill.Meet.State?) {
        guard state != shown?.state else { return }
        let opens = state.map { seen.opens($0) } ?? true
        announce(state, after: shown?.state, opens: opens)
        if opens { closing?.cancel() }
        shown = state.map { Pill.Meet($0, opened: opens || shown?.opened == true) }
        if opens, let shown {
            closing = Task { [weak self] in
                try? await Task.sleep(for: shown.opensFor)
                guard let self, !Task.isCancelled else { return }
                self.shown?.opened = false
                model?.showPill()
            }
        }
        // Not in here: what the pill reads isn't what's being followed.
        Task { [weak self] in self?.model?.showPill() }
    }

    /// Aloud, for VoiceOver: what the pill opens for, and each note the user starts and ends themselves.
    private func announce(_ state: Pill.Meet.State?, after old: Pill.Meet.State?, opens: Bool) {
        guard let state else { return }
        let noted = if case .recording(_, .note) = old { true } else { false }
        let notes = if case .recording(_, .note) = state { true } else { false }
        guard opens || (noted || notes) && !self.notes.notesWhenMuted else { return }
        let words = Pill.Meet(state, opened: true).words
        AccessibilityNotification.Announcement(noted ? "Note finished. \(words)" : words).post()
    }
}
