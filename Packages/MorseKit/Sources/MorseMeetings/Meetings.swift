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
            if !watching { _ = tell(.off) }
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
    @ObservationIgnored private var rules = MeetingRules()
    /// The meeting being recorded, and when it began.
    public internal(set) var recording: Meeting?
    var highlighter = HighlightSession()
    @ObservationIgnored public var onHighlight: ((MeetingHighlight, Bool) -> Void)?
    var recordingTime: Double? { live?.seconds ?? recording?.seconds }
    /// The user is muted in the call being recorded: what they say now is left out, unless they're `noting`.
    private var muteReading: Bool?
    public var muted: Bool { muteReading == true }
    /// A private voice note is in progress.
    public private(set) var noting = false
    public var automaticallyNoting: Bool { noting && recording?.timeline.notes?.last?.highlight == nil }
    public var voiceStart: Double? { noting ? recording?.timeline.notes?.last?.start : nil }
    /// The meeting being written up.
    public internal(set) var writing: Meeting.ID?
    /// How the call that just ended is coming along, until the user has seen it or another call starts.
    public internal(set) var notice: Notice?
    /// The meeting open on the page.
    public var shown: Meeting.ID? { didSet { line = nil } }
    /// The line of its transcript to go to, for a search result.
    public private(set) var line: Int?
    /// Changes each time, so the same line can be gone to again.
    public private(set) var visit = 0
    public func show(_ id: Meeting.ID, line: Int?) {
        shown = id
        self.line = line
        visit += 1
    }
    /// Newest first.
    public internal(set) var all: [Meeting] = [] { didSet { readForSearch() } }
    @ObservationIgnored public let prints: MeetingPrints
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
    var pending: [Meeting.ID: Task<Void, Never>] = [:] { didSet { readForSearch() } }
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
    @ObservationIgnored var live: (any MeetingCapture)?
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
        prints = MeetingPrints(library: library)
        self.defaults = defaults
        self.transcriber = transcriber
        self.grant = grant
        self.writers = writers
        watching = defaults.bool(forKey: Self.watchingKey)
        automatic = defaults.bool(forKey: Self.automaticKey)
        notesWhenMuted = defaults.bool(forKey: Self.notesWhenMutedKey)
        all = library.all()
        prints.use(all)
    }

    /// The model that finds meetings by what was meant. Nil while there's none, or search is off.
    public func useEncoder(_ encoder: MeetingEncoder?) { prints.use(encoder) }

    private func readForSearch() { prints.use(all, waiting: Set(pending.keys)) }

    /// Starts looking out for calls, if that's on. Never in snapshots or tests.
    public func start() {
        guard watcher == nil else { return }
        let watcher = CallWatcher { [weak self] event in Task { @MainActor in self?.handle(event) } }
        self.watcher = watcher
        if watching { watcher.start() }
    }

    private func tell(_ event: MeetingRules.Event) -> [MeetingRules.Command] {
        let commands = rules.handle(event)
        if offer != rules.offer { offer = rules.offer }
        return commands
    }

    func handle(_ event: CallEvent) {
        switch event {
        case .started(let call):
            guard watching else { return }
            let commands = tell(.started(call, byItself: automatic))
            // The last call's title has no place in this one, where the screen may be shared.
            if commands.contains(.offer) { notice = nil }
            if commands.contains(.join) { Task { if await joins(call) { await record() } } }
        case .ended(let call):
            if tell(.ended(call)).contains(.finish) { finish() }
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

    public func dismissOffer() { _ = tell(.no) }

    func wasDeclined(_ call: Call, now: Date = .now) -> Bool { rules.refuses(call, at: now) }

    public func dismissProblem() { problem = nil }
    public func dismissNotice() { notice = nil }

    /// What the user says until `endNote`, while muted, is kept as their own note.
    public func startNote(early: Double = 0) {
        guard muted, !noting, let live else { return }
        let mark = early == 0 ? highlightEvent(.voice) : nil
        noting = true
        let now = live.seconds
        recording?.timeline.startNote(at: max(0, now - early), highlight: mark, privateFrom: now)
        saveProgress()
    }

    public func endNote() {
        if closeNote() { saveProgress() }
    }

    @discardableResult
    private func closeNote() -> Bool {
        guard noting, let live else { return false }
        let automatic = automaticallyNoting
        noting = false
        recording?.timeline.endNote(at: live.seconds)
        if !automatic && highlightEditor == .quick && highlightDraft.isEmpty { hideNotes() }
        return true
    }

    /// Records the offered call, a call the user was asked about before, or any app's sound.
    public func record() async {
        let offered = offer
        guard tell(.record).contains(.open) else { return }
        starting = true
        defer { starting = false }
        problem = nil
        notice = nil
        let found = offered == nil ? await Task.detached { CallWatcher.now() }.value : (offered, nil)
        let call = found.0
        if offered == nil, let call { _ = tell(.found(call)) }
        // With the offer off, someone still has to notice this call ending.
        if call != nil { watcher?.start() }
        let platform = call.flatMap { MeetingPlatform.named($0.platform) }
        let library = library
        let meeting = begin(platform, app: found.1)
        let next: [MeetingRules.Command]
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
            if Task.isCancelled { _ = tell(.stop) }
            next = tell(.opened(true))
            // Stopped before it began.
            if next.contains(.drop) {
                Task.detached {
                    opened.stop()
                    try? library.delete(meeting.id)
                }
                if !watching { watcher?.stop() }
                return
            }
            live = opened
        } catch {
            log.error("couldn't record: \(error.localizedDescription, privacy: .public)")
            problem = "Morse couldn’t start recording. \(error.localizedDescription)"
            _ = tell(.opened(false))
            if !watching { watcher?.stop() }
            return
        }
        recording = meeting
        log.info("recording \(platform?.id ?? "manual", privacy: .public)")
        // The call ended while the sound was opening.
        if next.contains(.finish) { return finish() }
        follow(call)
    }

    func begin(_ platform: MeetingPlatform?, app: String? = nil, at now: Date = .now) -> Meeting {
        var meeting = Meeting(platform: platform, app: app, started: now)
        meeting.grant = grant()
        return meeting
    }

    func observeCall(_ look: (view: CallView, speaking: [String])?, at time: Double) {
        if let look {
            recording?.timeline.add(look.view, speaking: look.speaking, at: time)
        }
        let changed = muteReading != look?.view.muted
        if changed {
            muteReading = look?.view.muted
            // They muted a moment before this look, and may already be talking.
            if muted, notesWhenMuted, !noting { return startNote(early: 2) }
        }
        // An unreadable mute status disables new notes. Only a confirmed unmute ends an open one.
        let ended = look?.view.muted == false && closeNote()
        if changed || ended { saveProgress() }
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
                    self?.observeCall(look, at: time)
                }
                ticks += 1
                // After a crash, only what's saved says the user was muted, and unclear speech is shared.
                if ticks.isMultiple(of: self?.muted == true ? 3 : 20) { self?.saveProgress() }
                if self?.live?.failed == true { self?.recordingFailed() }
                if let live = self?.live, live.quietFor > MeetingRules.forgotten { self?.stop() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// So a crash loses the end of a call, not its names. Also call it when the app quits.
    @discardableResult
    public func saveProgress() -> Bool {
        guard var meeting = recording, let live else { return false }
        meeting.seconds = live.seconds
        meeting.missedCall = !live.heardCall
        // Until `stop` saves it whole: a full disk can stop that save too.
        meeting.cutShort = true
        do {
            try library.folder(meeting.id).save(meeting)
            return true
        } catch {
            problem = "Morse couldn’t save meeting progress. Check your free disk space."
            return false
        }
    }

    private func recordingFailed() {
        problem = "Morse stopped taking notes because it couldn’t save the recording. Check your free disk space."
        recording?.cutShort = true
        stop()
    }

    public func stop() {
        // While the sound is still opening, `record` lets go of it.
        if tell(.stop).contains(.finish) { finish() }
    }

    private func finish() {
        closeNote()
        highlightEvent(.finish)
        guard var meeting = recording, let live else { return }
        looks?.cancel()
        looks = nil
        muteReading = nil
        meeting.seconds = live.seconds
        meeting.missedCall = !live.heardCall
        // Closing a microphone takes a while: never on the main thread.
        let closing = Task.detached(priority: .userInitiated) { live.stop() }
        self.live = nil
        recording = nil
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
        public func previewEditor(_ sample: Meeting?) {
            guard live == nil else { return }
            recording = sample
            highlighter = HighlightSession()
        }

        /// Made-up meetings, for snapshots.
        public func showForSnapshot(_ meetings: [Meeting] = []) { all = meetings }
    #endif
}
