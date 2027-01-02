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
    private let notepad = MeetingNotepad()
    private var editor = HighlightEditor.closed
    private var current: Meeting.ID?
    private var feedback: Task<Void, Never>?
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

    func highlight() { notes.highlight() }

    func quickNote() {
        if notes.highlightEditor == .pad { return notepad.focus() }
        guard model?.pill.model.canShowQuickNote == true else { return notes.expandNotes() }
        notes.quickNote()
    }

    private var showsQuickNote: Bool {
        notes.highlightEditor == .quick && (!notes.noting || notes.automaticallyNoting)
    }

    private func refreshControls() {
        guard case .recording = shown?.state else { return }
        shown?.quick = showsQuickNote
        shown?.opened = true
        model?.showPill()
    }

    private func positionNotes() {
        guard let pill = model?.pill else { return }
        notepad.update(notes, anchor: pill.meetingAnchor, pill: pill.model)
    }

    private func confirm(_ value: Pill.Meet.Feedback) {
        guard notes.recording != nil else { return }
        feedback?.cancel()
        shown?.feedback = value
        shown?.opened = true
        model?.showPill()
        AccessibilityNotification.Announcement(value.words).post()
        feedback = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled else { return }
            shown?.feedback = nil
            refreshControls()
        }
    }

    /// Opens a meeting, at a line of its transcript.
    func open(_ meeting: Meeting.ID, at line: Int?) {
        notes.show(meeting, line: line)
        openPage()
    }

    /// The pill or the notch shows meeting notes from now on.
    func show(in model: AppModel) {
        self.model = model
        model.pill.model.meetingNotes = notes
        model.pill.model.meet = { [weak self] in self?.act($0) }
        guard AppDefaults.launch.acceptsInput else { return }
        model.pill.onPlace = { [weak self] in
            if self?.editor != .closed { self?.positionNotes() }
        }
        notes.onHighlight = { [weak self] mark, saved in
            self?.confirm(saved ? .saved : .highlighted(mark.emphasis, after: self?.shown?.feedback))
        }
        follow()
    }

    private func act(_ action: Pill.MeetAction) {
        switch action {
        case .take: Task { await notes.record() }
        case .decline: notes.dismissOffer()
        case .stop, .cancelStop:
            shown?.stopping = action == .stop
            model?.pill.model.focusQuickNote = action == .cancelStop && showsQuickNote
            refreshControls()
        case .confirmStop:
            guard shown?.stopping == true else { return }
            notes.stop()
        case .highlight: highlight()
        case .quickNote:
            if showsQuickNote { notes.hideNotes() } else { quickNote() }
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
        let (state, id, next) = withObservationTracking {
            (Pill.Meet.State(notes), notes.recording?.id, notes.highlightEditor)
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        let changed = id != current
        if changed {
            feedback?.cancel()
            current = id
            model?.useMeetingKeys()
        }
        update(state)
        if changed || editor != next {
            editor = next
            model?.pill.model.focusQuickNote = showsQuickNote
            refreshControls()
            positionNotes()
        }
    }

    private func update(_ state: Pill.Meet.State?) {
        guard state != shown?.state else { return }
        let opens = state.map { seen.opens($0) } ?? true
        announce(state, after: shown?.state, opens: opens)
        if opens {
            closing?.cancel()
            closing = nil
        }
        shown = state.map { Pill.Meet($0, opened: opens, continuing: shown) }
        if case .recording = state {
            shown?.quick = showsQuickNote
            shown?.opened = true
        }
        if opens, let shown, !shown.isRecording {
            closing = Task { [weak self] in
                try? await Task.sleep(for: shown.opensFor)
                guard let self, !Task.isCancelled else { return }
                closing = nil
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
