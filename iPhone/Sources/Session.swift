import AVFoundation
import MorseCompanion
import Observation
import Speech
import UIKit

@Observable @MainActor
final class Session {
    enum Phase { case ready, requesting, listening, finishing, asking, working, confirming, answering }
    private(set) var phase = Phase.ready
    let chat = ChatGPT()
    let setup = PhoneSetup()
    var showingAccount = false
    var showingSetup = false
    private var request: Task<Void, Never>?
    /// Morse is waiting for this: the user's words, an empty yes, or nil to stop.
    private var answer: CheckedContinuation<String?, Never>?
    /// What's being typed or heard.
    var text = ""
    private(set) var history: [Exchange]
    /// The request under way.
    private(set) var current: Exchange?
    /// What Morse is doing about it, or asking.
    private(set) var step = ""
    /// Why listening or a command didn't start.
    private(set) var notice = ""
    private let status = LiveStatus()
    private(set) var levels = VoiceLevels()
    @ObservationIgnored private var meter = VoiceMeter()

    @ObservationIgnored private var speech = SpeechTurn()
    private var capture: Capture?
    private var timeout: Task<Void, Never>?
    private let answerTimeout: TimeInterval = 120
    private var generation = 0
    /// Whether the last words were spoken. Morse listens for an answer only when they were.
    private var spoken = false

    init() {
        history =
            UserDefaults.standard.data(forKey: "history").flatMap {
                try? JSONDecoder().decode([Exchange].self, from: $0)
            } ?? []
        for index in history.indices where history[index].reply.isEmpty {
            history[index].reply = "Morse closed before this finished. Check how far it got."
        }
        StopMorse.action = { [weak self] in self?.stop() }
    }

    /// Where listening starts from and goes back to.
    private var idle: Phase { answer == nil ? .ready : .answering }
    /// Whether Morse is waiting on the user to go on with a task.
    var asking: Bool { answer != nil }
    /// A command had to get iPhone control ready, and hasn't opened another app yet. Leaving Morse stops it.
    private(set) var preparing = false
    var waiting: Bool { phase == .ready || phase == .answering }

    func useFoldingIsland() {
        status.folds = true
    }

    func listen() async throws {
        guard waiting, !showingAccount, !showingSetup else { return }
        generation += 1
        let id = generation
        phase = .requesting
        notice = ""
        do {
            guard await AVAudioApplication.requestRecordPermission() else { throw VoiceFailure.microphone }
            guard generation == id else { throw CancellationError() }
            let permission = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { @Sendable status in continuation.resume(returning: status) }
            }
            guard permission == .authorized else { throw VoiceFailure.speech }
            try Task.checkCancellation()
            // Permission sheets dismiss asynchronously. Never start capture after leaving Morse.
            for _ in 0..<20 where UIApplication.shared.applicationState == .inactive && generation == id {
                try await Task.sleep(for: .milliseconds(50))
            }
            guard generation == id, UIApplication.shared.applicationState == .active else { throw CancellationError() }
            let recording = Capture()
            capture = recording
            speech = SpeechTurn()
            levels = VoiceLevels()
            meter = VoiceMeter()
            try recording.start { [weak self] rms, seconds in
                guard let self, generation == id, phase == .listening else { return }
                receiveAudio(rms: rms, seconds: seconds)
            } update: { [weak self] words, final, failed in
                guard let self, generation == id else { return }
                if let words { text = words }
                handle(speech.transcription(words, final: final, failed: failed))
            }
            text = ""
            phase = .listening
            status.show(.listening(levels))
            expire(after: 30)
        } catch {
            if generation == id {
                cancel()
                notice = (error as? VoiceFailure)?.errorDescription ?? "Couldn’t start listening. Try again."
            }
            throw error
        }
    }

    private func receiveAudio(rms: Float, seconds: Double) {
        handle(speech.audio(rms: rms, seconds: seconds))
        guard phase == .listening, let reading = meter.sample(rms: rms, seconds: seconds) else { return }
        if levels != reading.levels { levels = reading.levels }
        if reading.publish { status.updateMeter(levels) }
    }

    func finish() {
        guard phase == .listening else { return }
        handle(speech.finish())
    }

    private func handle(_ event: SpeechTurn.Event) {
        switch event {
        case .wait: break
        case .finish:
            phase = .finishing
            capture?.endAudio()
            status.show(.processing)
            expire(after: 4)
        case .submit(let words):
            stopCapture()
            phase = idle
            guard UIApplication.shared.applicationState == .active else { return cancel() }
            text = words
            run(spoken: true)
        case .discard:
            cancel()
            notice = "Couldn’t finish listening. Try again or type."
        }
    }

    private func stopCapture() {
        generation += 1
        timeout?.cancel()
        capture?.stop()
        capture = nil
    }

    private func expire(after seconds: Int) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.cancel()
            self?.notice = "Didn’t catch that. Try again or type."
        }
    }

    /// Stops listening, or a request that hasn't touched the phone.
    func cancel() {
        // Once another app is open, stop() ends the run so automation is turned off first.
        guard phase != .working, phase != .confirming, phase != .answering else { return }
        let thinking = phase == .asking
        stopCapture()
        // Keep a typed draft.
        if phase != .ready { text = "" }
        phase = idle
        // Still waiting for an answer, so the task goes on.
        guard answer == nil else { return status.show(.working(step), staleAfter: answerTimeout) }
        status.end()
        request?.cancel()
        request = nil
        if thinking { finish("Stopped.") }
    }

    func stop() {
        if phase == .requesting || phase == .listening || phase == .finishing { cancel() }
        guard [.working, .confirming, .answering].contains(phase) else { return cancel() }
        request?.cancel()
        reply(nil)
    }

    /// Answers what Morse asked. Nil stops the task.
    func reply(_ words: String?) {
        answer?.resume(returning: words)
        answer = nil
    }

    func clear() {
        history = []
        save()
    }

    func edit() { notice = "" }

    func run(spoken: Bool = false) {
        guard waiting, UIApplication.shared.applicationState == .active else { return }
        edit()
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        self.spoken = spoken
        text = ""
        if phase == .answering { return reply(words) }
        let command = Command(words)
        if command == nil, !chat.connected {
            text = words
            status.end(.review("Connect ChatGPT"))
            notice = chat.signedIn ? "Check your ChatGPT connection." : "Connect ChatGPT for that, or try “Open Notes”."
            return
        }
        current = Exchange(request: words, accountID: chat.signedIn ? chat.account?.id : nil)
        save()
        switch command {
        case .calculate(let math, false):
            let answer = "\(math.expression) = \(math.result.formatted())"
            status.end(.done(answer))
            finish(answer)
        case .calculate(let math, true):
            begin(.working, "Opening Calculator") { try await self.calculate(math, with: $0) }
        case .open(let app):
            open(app)
        case nil:
            begin(.asking, "Thinking") { try await self.plan(words, with: $0) }
        }
    }

    private func open(_ app: PhoneApp) {
        phase = .working
        show("Opening \(app.name)")
        Task {
            let opened: Bool
            if OpenPhoneApp(app.bundleID) {
                opened = true
            } else if let url = app.launchURL {
                opened = await UIApplication.shared.open(url)
            } else {
                opened = false
            }
            let result = opened ? "Opened \(app.name)." : "Couldn’t open \(app.name). Check that it’s installed."
            status.end(opened ? .stopped : .review(result))
            finish(result)
        }
    }

    private func plan(_ question: String, with phone: PhoneDriving) async throws -> PhoneRun.Outcome {
        // The last few, so “now do 3x3” makes sense.
        let recent = history.filter { $0.canShare(with: chat.account?.id) }.suffix(5).map { past in
            let asides = past.asides.map { " You asked “\($0.question)” and they said “\($0.answer)”." }.joined()
            return "- “\(past.request)”:\(asides) \(past.reply.prefix(300))"
        }
        return try await PhoneRun(
            hands: phone, plan: { try await self.chat.plan($0, picture: $1) }, earlier: recent,
            now: Date.now.formatted(date: .complete, time: .shortened)
        ).run(question)
    }

    private func calculate(_ math: Calculation, with phone: PhoneDriving) async throws -> PhoneRun.Outcome {
        let answer = math.result.formatted()
        do {
            switch try await CalculatorRun(hands: phone).enter(math) {
            case .shown: return .done("Calculator shows \(answer).")
            case .entered(let seen):
                return .review(
                    "The answer is \(answer), but Morse couldn’t find it in Calculator."
                        + (seen.isEmpty ? "" : "\nSaw: \(seen)"))
            case .noKeys(let seen):
                // Another layout. Let ChatGPT work it out from what's on screen.
                if chat.connected, let current { return try await plan(current.request, with: phone) }
                return .review(
                    "Morse calculated \(answer). Calculator’s keys weren’t on screen. Switch it to Basic and try again."
                        + (seen.isEmpty ? "" : "\nSaw: \(seen)"))
            }
        } catch let failure as PhoneFailure where [.missing, .hidden, .uncertain].contains(failure) {
            return .review(
                "Morse calculated \(answer). Some keys may have been pressed. Check Calculator before trying again.")
        } catch PhoneFailure.stopped(let reason) {
            return .review("Morse calculated \(answer). \(reason)")
        }
    }

    /// Runs one command that may open and control other apps. Automation is always turned off after.
    private func begin(
        _ first: Phase, _ message: String, _ work: @escaping @MainActor (PhoneDriving) async throws -> PhoneRun.Outcome
    ) {
        let id = current?.id
        phase = first
        step = message
        status.show(first == .asking ? .thinking : .working(message))
        let phone = PhoneDriving { [weak self] event in
            guard let self else { return nil }
            switch event {
            case .leaving:
                // ChatGPT can take a while. Never take over the phone after the user has left Morse.
                // Setting up can too, and iOS may have just closed a prompt.
                for _ in 0..<20 where preparing && UIApplication.shared.applicationState == .inactive {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                guard !Task.isCancelled,
                    phase != .asking && !preparing || UIApplication.shared.applicationState == .active
                else { return nil }
                preparing = false
                phase = .working
            case .step(let text): show(text)
            case .blocked(let text):
                step = text
                status.show(.working(text))
            case .expired: stop()
            case .prepare:
                show("Getting iPhone control ready")
                preparing = true
                return await setup.prepare()
            case .confirm(let question): return await wait(for: question, .confirming)
            case .ask(let question):
                let answer = await wait(for: question, .answering)
                if let answer { current?.asides.append(.init(question: question, answer: answer)) }
                return answer
            }
            return ""
        }
        request = Task {
            var outcome: PhoneRun.Outcome
            do { outcome = try await work(phone) } catch PhoneFailure.stopped(let reason) {
                outcome = .review(reason)
            } catch {
                outcome = .review(
                    phone.expired
                        ?? (Task.isCancelled || error is CancellationError ? "Stopped." : ChatGPT.message(error)))
            }
            // Canceled before touching anything. Something else may already be running.
            if current?.id != id { return }
            if await !phone.stop() {
                outcome = .review("Morse couldn’t confirm automation stopped. Close Morse and check the phone.")
            }
            request = nil
            preparing = false
            switch outcome {
            case .done(let text):
                status.end(.done(text))
                finish(text)
            case .review(let text):
                // Whoever pressed Stop doesn't need an alert about it.
                status.end(text == "Stopped." ? .stopped : .review(text))
                finish(text)
            }
        }
    }

    private func show(_ text: String) {
        step = text
        status.show(.working(text))
    }

    /// The end of a request, kept on this phone.
    private func finish(_ reply: String) {
        phase = .ready
        step = ""
        guard var done = current else { return }
        done.reply = reply
        done.date = .now
        current = nil
        history = (history + [done]).suffix(30)
        save()
    }

    private func save() {
        let all = history + [current].compactMap { $0 }
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: "history")
    }

    /// Shows a question and waits up to two minutes for the answer.
    private func wait(for question: String, _ asking: Phase) async -> String? {
        guard !Task.isCancelled else { return nil }
        step = question
        status.show(.working(question), staleAfter: answerTimeout)
        phase = asking
        let late = Task { [weak self, answerTimeout] in
            try await Task.sleep(for: .seconds(answerTimeout))
            self?.stop()
        }
        let given = await withCheckedContinuation { waiting in
            answer = waiting
            if asking == .answering, spoken { Task { try? await listen() } }
        }
        late.cancel()
        phase = .working
        show(given == nil ? "Stopping" : "Carrying on")
        return given
    }
}
