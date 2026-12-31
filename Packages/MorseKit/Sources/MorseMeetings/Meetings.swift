import Foundation
import MorseCore
import MorseModels
import Observation

/// Meeting notes: notices a call, offers to take notes, records both sides while the user has
/// said yes, then writes it up. The audio is deleted once the transcript is saved.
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
    public internal(set) var writing: Meeting.ID?
    /// How the call that just ended is coming along, until the user has seen it or another call starts.
    public internal(set) var notice: Notice?
    /// The meeting open on the page.
    public var shown: Meeting.ID?
    /// Newest first.
    public internal(set) var all: [Meeting] = []
    /// The last thing that went wrong, for the page and the pill.
    public internal(set) var problem: String?

    public struct Rewrite {
        /// The model's name.
        public let name: String
        let task: Task<Void, Never>
    }
    /// Meetings whose notes are being written again.
    public internal(set) var rewriting: [Meeting.ID: Rewrite] = [:]
    /// Why the last try at that didn't work. The notes stay as they were.
    public internal(set) var rewriteProblem: [Meeting.ID: String] = [:]
    /// What last wrote a meeting's notes again, since Morse opened.
    public internal(set) var rewroteWith: [Meeting.ID: NotesWriter] = [:]

    /// Whether a model may write this meeting's notes without the user naming one.
    public func canWriteNotes(_ meeting: Meeting) -> Bool { !writers(meeting.grant).isEmpty }

    /// Meetings being written up or waiting for their turn.
    var pending: [Meeting.ID: Task<Void, Never>] = [:]
    public func isPending(_ id: Meeting.ID) -> Bool { pending[id] != nil }

    public let library: MeetingLibrary
    private let defaults: UserDefaults
    /// Turns a piece of audio into text.
    public typealias Transcribe = @Sendable ([Float]) async throws -> String
    let transcriber: @MainActor () async throws -> Transcribe
    /// The permission a meeting recorded now is given.
    private let grant: @MainActor () -> UUID?
    /// What can write the notes of a meeting with that permission, best first.
    let writers: @MainActor (UUID?) -> [NotesWriter]
    @ObservationIgnored private var watcher: CallWatcher?
    /// The sound is opening.
    public private(set) var starting = false
    @ObservationIgnored private var live: MeetingRecording?
    @ObservationIgnored private var recordedCall: Call?
    /// The last call the user said no to or stopped, and when, or when it ended.
    @ObservationIgnored private var declined: (call: Call, at: Date)?
    @ObservationIgnored private var looks: Task<Void, Never>?
    @ObservationIgnored var queue: Task<Void, Never>?
    let log = Log.make("meetings")

    public struct Notice: Equatable, Sendable {
        public enum State: Sendable { case writing, ready, failed }
        public let meeting: Meeting.ID
        public var state = State.writing
    }

    /// `transcriber` is asked once for each meeting, and what it gives is let go when the transcript is
    /// written. It throws while no speech model is ready.
    public init(
        library: MeetingLibrary, defaults: UserDefaults,
        transcriber: @escaping @MainActor () async throws -> Transcribe,
        grant: @escaping @MainActor () -> UUID? = { nil },
        writers: @escaping @MainActor (UUID?) -> [NotesWriter]
    ) {
        self.library = library
        self.defaults = defaults
        self.transcriber = transcriber
        self.grant = grant
        self.writers = writers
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
        let meeting = begin(platform, app: found.1)
        do {
            // Bluetooth can take seconds to open.
            let opened = try await Task.detached(priority: .userInitiated) {
                var unfinished = meeting
                unfinished.cutShort = true
                let folder = try library.create(unfinished)
                do {
                    return try MeetingRecording(folder: folder)
                } catch {
                    try? library.delete(meeting.id)
                    throw error
                }
            }.value
            // Stopped before it began.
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

    func begin(_ platform: MeetingPlatform?, app: String? = nil, at now: Date = .now) -> Meeting {
        var meeting = Meeting(platform: platform, app: app, started: now)
        meeting.grant = grant()
        return meeting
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
        // Until `stop` saves it whole: a full disk can stop that save too.
        meeting.cutShort = true
        try? library.folder(meeting.id).save(meeting)
    }

    private func recordingFailed() {
        problem = "Morse stopped taking notes because it couldn’t save the recording. Check your free disk space."
        recording?.cutShort = true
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

    public func delete(_ id: Meeting.ID) {
        do {
            try library.delete(id)
            cancelRewrite(id)
            // The next meeting shouldn't wait for an answer nobody wants.
            pending[id]?.cancel()
            rewriteProblem[id] = nil
            rewroteWith[id] = nil
            all.removeAll { $0.id == id }
            if notice?.meeting == id { notice = nil }
        } catch {
            problem = "Morse couldn’t delete that meeting."
        }
    }

    #if DEBUG
        /// Made-up meetings, for snapshots.
        public func showForSnapshot(_ meetings: [Meeting] = []) { all = meetings }
    #endif
}
