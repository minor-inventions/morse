import Foundation
import MorseCore
import MorseModels
import Observation

/// Meeting notes: notices a call, offers to take notes, records both sides while the user has
/// said yes, then writes it up on this Mac. The audio is deleted once the transcript is saved.
@MainActor
@Observable
public final class Meetings {
    /// Whether Morse looks out for calls. Off until the user turns it on.
    public var watching: Bool {
        didSet {
            guard watching != oldValue else { return }
            defaults.set(watching, forKey: Self.watchingKey)
            if !watching { offer = nil }
            // A recording still needs to know when its call ends.
            if watching { watcher?.start() } else if recording == nil, !starting { watcher?.stop() }
        }
    }
    static let watchingKey = "meetingsWatch"
    /// Starts on its own once the user has joined a call, instead of asking. Only with `watching`.
    public var automatic: Bool {
        didSet { defaults.set(automatic, forKey: Self.automaticKey) }
    }
    static let automaticKey = "meetingsAutomatic"
    /// Muting starts a note to themselves, without the button.
    public var notesWhenMuted: Bool {
        didSet { defaults.set(notesWhenMuted, forKey: Self.notesWhenMutedKey) }
    }
    static let notesWhenMutedKey = "meetingsNotesWhenMuted"

    /// A call Morse is offering to take notes on.
    public private(set) var offer: Call?
    /// The meeting being recorded, and when it began.
    public private(set) var recording: Meeting?
    /// The user is muted in the call being recorded: what they say now is left out, unless they're `noting`.
    public private(set) var muted = false
    /// The user pressed the button to say a note to themselves.
    public private(set) var noting = false
    /// The meeting being written up.
    public private(set) var writing: Meeting.ID?
    /// How the call that just ended is coming along, until the user has seen it or another call starts.
    public internal(set) var notice: Notice?
    /// The meeting open on the page.
    public var shown: Meeting.ID?
    /// Newest first.
    public private(set) var all: [Meeting] = []
    /// The last thing that went wrong, for the page and the panel.
    public private(set) var problem: String?

    public let library: MeetingLibrary
    private let defaults: UserDefaults
    private let transcribe: MeetingWriter.Transcribe
    private let engine: @MainActor () -> (any LocalTextEngine)?
    @ObservationIgnored private var watcher: CallWatcher?
    /// The sound is opening.
    public private(set) var starting = false
    @ObservationIgnored private var live: MeetingRecording?
    @ObservationIgnored private var recordedCall: Call?
    /// The last call the user said no to or stopped, and when, or when it ended.
    @ObservationIgnored private var declined: (call: Call, at: Date)?
    @ObservationIgnored private var looks: Task<Void, Never>?
    @ObservationIgnored private var queue: Task<Void, Never>?
    private let log = Log.make("meetings")

    public struct Notice: Equatable, Sendable {
        public enum State: Sendable { case writing, ready, failed }
        public let meeting: Meeting.ID
        public var state = State.writing
    }

    /// `transcribe` turns a piece of audio into text; it throws while no speech model is ready.
    public init(
        library: MeetingLibrary, defaults: UserDefaults,
        transcribe: @escaping @Sendable ([Float]) async throws -> String,
        engine: @escaping @MainActor () -> (any LocalTextEngine)?
    ) {
        self.library = library
        self.defaults = defaults
        self.transcribe = transcribe
        self.engine = engine
        watching = defaults.bool(forKey: Self.watchingKey)
        automatic = defaults.bool(forKey: Self.automaticKey)
        notesWhenMuted = defaults.bool(forKey: Self.notesWhenMutedKey)
        all = library.all()
    }

    /// Starts looking out for calls, if that's on. Never in snapshots or tests.
    public func start() {
        guard watcher == nil else { return }
        let watcher = CallWatcher { [weak self] event in Task { @MainActor in self?.handle(event) } }
        self.watcher = watcher
        if watching { watcher.start() }
    }

    /// Writes up what a quit or a crash left. Call once a speech model is ready.
    public func resume() {
        for meeting in all {
            // A quit between saving the transcript and deleting the audio.
            if meeting.stage == .done { library.folder(meeting.id).deleteAudio() } else { write(meeting.id) }
        }
    }

    func handle(_ event: CallEvent) {
        switch event {
        case .started(let call):
            guard watching, recording == nil, !starting else { return }
            offer = call
            // The last call's title has no place in this one, where the screen may be shared.
            notice = nil
            if automatic, !wasDeclined(call) { Task { if await joins(call) { await record() } } }
        case .ended(let call):
            if offer == call { offer = nil }
            if declined?.call == call { declined?.at = .now }
            if recordedCall == call {
                recordedCall = nil
                stop()
            }
        }
    }

    /// Waits for the call's own controls: a lobby uses the microphone too. The offer stays up meanwhile,
    /// so when Morse can't tell, the user can still say yes or no. False once that's settled.
    func joins(
        _ call: Call, every pause: Duration = .seconds(2),
        inCall: @escaping @Sendable (Call) async -> Bool = { MeetingWindow.shows($0) }
    ) async -> Bool {
        while automatic, offer == call {
            // Reading another app can be slow: never on the main thread.
            let joined = await Task.detached(priority: .utility) { await inCall(call) }.value
            guard automatic, offer == call else { return false }
            if joined { return true }
            try? await Task.sleep(for: pause)
        }
        return false
    }

    public func dismissOffer() {
        if let offer { declined = (offer, .now) }
        offer = nil
    }

    /// A call that goes quiet and comes back looks new. After a no, Morse asks again rather than starting.
    func wasDeclined(_ call: Call, now: Date = .now) -> Bool {
        guard let declined, declined.call == call else { return false }
        return now.timeIntervalSince(declined.at) < 600
    }

    public func dismissProblem() { problem = nil }
    public func dismissNotice() { notice = nil }

    /// What the user says until `endNote`, while muted, is kept as their own note.
    public func startNote(early: Double = 0) {
        guard muted, !noting, let live else { return }
        noting = true
        recording?.timeline.startNote(at: max(0, live.seconds - early))
        saveProgress()
    }

    public func endNote() {
        guard noting, let live else { return }
        noting = false
        recording?.timeline.endNote(at: live.seconds)
    }

    /// Nobody left a call running on purpose with this many silent seconds.
    private static let forgotten = 600.0

    /// Records the offered call, a call the user was asked about before, or any app's sound.
    public func record() async {
        guard recording == nil, !starting else { return }
        starting = true
        defer { starting = false }
        let offered = offer
        offer = nil
        declined = nil
        problem = nil
        notice = nil
        let found = offered == nil ? await Task.detached { CallWatcher.now() }.value : (offered, nil)
        let call = found.0
        recordedCall = call
        // With the offer off, someone still has to notice this call ending.
        if call != nil { watcher?.start() }
        let platform = call.flatMap { MeetingPlatform.named($0.platform) }
        let library = library
        let meeting = Meeting(platform: platform, app: found.1, started: .now)
        do {
            // Bluetooth can take seconds to open.
            let opened = try await Task.detached(priority: .userInitiated) {
                let folder = try library.create(meeting)
                do {
                    return try MeetingRecording(folder: folder)
                } catch {
                    try? library.delete(meeting.id)
                    throw error
                }
            }.value
            // Asked for by voice or chat, then stopped before it began.
            if Task.isCancelled {
                Task.detached {
                    opened.stop()
                    try? library.delete(meeting.id)
                }
                recordedCall = nil
                if !watching { watcher?.stop() }
                return
            }
            live = opened
        } catch {
            log.error("couldn't record: \(error.localizedDescription, privacy: .public)")
            problem = "Morse couldn’t start recording. \(error.localizedDescription)"
            recordedCall = nil
            if !watching { watcher?.stop() }
            return
        }
        recording = meeting
        log.info("recording \(platform?.id ?? "manual", privacy: .public)")
        // The call ended while the sound was opening.
        if call != nil, recordedCall == nil { return stop() }
        follow(call)
    }

    /// Reads who is there and who is lit while the call goes on.
    private func follow(_ call: Call?) {
        let window = call.flatMap { call in
            MeetingPlatform.named(call.platform).map { MeetingWindow(platform: $0, bundleID: call.bundleID) }
        }
        looks = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                if let window, let live = self?.live {
                    let time = live.seconds
                    // Reading another app can be slow: never on the main thread.
                    let look = await Task.detached(priority: .utility) { await window.look() }.value
                    guard !Task.isCancelled else { return }
                    let muted = look?.view.muted == true
                    let changed = self?.muted != muted
                    if changed {
                        self?.muted = muted
                        // They muted a moment before this look, and may already be talking.
                        if muted, self?.notesWhenMuted == true { self?.startNote(early: 2) }
                    }
                    // Unmuting is for talking to the call.
                    if look?.view.muted == false { self?.endNote() }
                    if let look {
                        self?.recording?.timeline.add(look.view, speaking: look.speaking, at: time)
                    }
                    if changed { self?.saveProgress() }
                }
                ticks += 1
                // After a crash, only what's saved says the user was muted, and unclear speech is shared.
                if ticks.isMultiple(of: self?.muted == true ? 3 : 20) { self?.saveProgress() }
                if self?.live?.failed == true { self?.recordingFailed() }
                if let live = self?.live, live.quietFor > Self.forgotten { self?.stop() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// So a crash loses the end of a call, not its names. Also call it when the app quits.
    public func saveProgress() {
        guard var meeting = recording, let live else { return }
        meeting.seconds = live.seconds
        meeting.missedCall = !live.heardCall
        try? library.folder(meeting.id).save(meeting)
    }

    private func recordingFailed() {
        problem = "Morse stopped taking notes because it couldn’t save the recording. Check your free disk space."
        stop()
    }

    public func stop() {
        endNote()
        guard var meeting = recording, let live else { return }
        // Still going, so the user is the one who stopped it.
        if let recordedCall { declined = (recordedCall, .now) }
        looks?.cancel()
        looks = nil
        muted = false
        meeting.seconds = live.seconds
        meeting.missedCall = !live.heardCall
        // Closing a microphone takes a while: never on the main thread.
        let closing = Task.detached(priority: .userInitiated) { live.stop() }
        self.live = nil
        recording = nil
        recordedCall = nil
        if !watching { watcher?.stop() }
        do {
            try library.folder(meeting.id).save(meeting)
        } catch {
            log.error("couldn't save a meeting: \(error.localizedDescription, privacy: .public)")
        }
        all.insert(meeting, at: 0)
        notice = Notice(meeting: meeting.id)
        write(meeting.id, after: closing)
    }

    /// Writes meetings up one at a time, in order.
    private func write(_ id: Meeting.ID, after closing: Task<Void, Never>? = nil) {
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
            let writer = MeetingWriter(transcribe: transcribe)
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
        guard let engine = engine(), let meeting = all.first(where: { $0.id == id }) else { return }
        let said = meeting.transcript
        do {
            guard let written = try await MeetingNotes(engine: engine).write(said) else { return }
            guard var meeting = all.first(where: { $0.id == id }) else { return }
            meeting.notes = written.notes
            if let title = written.title { meeting.title = title }
            try library.folder(id).save(meeting)
            replace(meeting)
        } catch {
            log.error("couldn't write notes: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func replace(_ meeting: Meeting) {
        if let index = all.firstIndex(where: { $0.id == meeting.id }) { all[index] = meeting }
    }

    public func delete(_ id: Meeting.ID) {
        do {
            try library.delete(id)
            all.removeAll { $0.id == id }
            if notice?.meeting == id { notice = nil }
        } catch {
            problem = "Morse couldn’t delete that meeting."
        }
    }

    #if DEBUG
        /// Made-up meetings, for snapshots.
        public func showForSnapshot(
            _ meetings: [Meeting] = [], offer: Call? = nil, recording: Bool = false, muted: Bool = false,
            noting: Bool = false, notice: Notice.State? = nil
        ) {
            all = meetings
            self.offer = offer
            self.muted = muted
            self.noting = noting
            self.notice = notice.flatMap { state in meetings.first.map { Notice(meeting: $0.id, state: state) } }
            self.recording = recording ? Meeting(platform: .zoom, started: .now.addingTimeInterval(-724)) : nil
        }
    #endif
}
