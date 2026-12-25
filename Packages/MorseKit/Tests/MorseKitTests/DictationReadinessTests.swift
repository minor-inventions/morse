import AVFoundation
import Foundation
import MorseAudio
import MorseContext
import MorseDictation
import MorseSpeech
import Testing

@testable import MorseShell

@Suite struct DictationReadinessTests {
    private let launch = DictationReadiness(phase: .loading, hasModel: false)

    private func expect(
        _ start: DictationReadiness, _ events: [DictationReadiness.Event], phase: Pill.Phase,
        problem: Problem? = nil, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let end = events.reduce(start) { $0.after($1) }
        #expect(end.phase == phase, sourceLocation: sourceLocation)
        #expect(end.problem == problem, sourceLocation: sourceLocation)
    }

    @Test("The first load ends ready, or says what went wrong")
    func firstLoad() {
        expect(launch, [.modelReady], phase: .idle)
        expect(launch, [.modelFailed(.modelFailed)], phase: .problem, problem: .modelFailed)
        expect(launch, [.modelFailed(.modelDidntMatch)], phase: .problem, problem: .modelDidntMatch)
    }

    @Test("A dismissed failure leaves nothing to dictate with, until a retry loads")
    func dismissedThenReady() {
        expect(launch, [.modelFailed(.modelFailed), .dismissed], phase: .loading)
        expect(launch, [.modelFailed(.modelFailed), .dismissed, .modelReady], phase: .idle)
    }

    @Test(
        "A retry that loads clears the model's problem by itself",
        arguments: [Problem.modelFailed, .modelDidntMatch])
    func problemThenReady(problem: Problem) {
        expect(launch, [.modelFailed(problem), .modelReady], phase: .idle)
    }

    @Test("Every failed retry shows, and the last one counts")
    func failsAgain() {
        expect(
            launch, [.modelFailed(.modelFailed), .dismissed, .modelFailed(.modelFailed)],
            phase: .problem, problem: .modelFailed)
        expect(
            launch, [.modelFailed(.modelFailed), .modelFailed(.modelDidntMatch)],
            phase: .problem, problem: .modelDidntMatch)
        expect(
            launch,
            [.modelFailed(.modelFailed), .dismissed, .modelFailed(.modelFailed), .dismissed, .modelReady],
            phase: .idle)
    }

    @Test("A problem that isn't the model's stays up when the model loads, and closes to ready")
    func otherProblem() {
        let start = DictationReadiness(phase: .problem, problem: .notInApplications, hasModel: false)
        expect(start, [.modelReady], phase: .problem, problem: .notInApplications)
        expect(start, [.modelReady, .dismissed], phase: .idle)
    }

    @Test("With a model loaded, a failed switch changes nothing")
    func failedSwitch() {
        for phase in [Pill.Phase.idle, .listening, .working] {
            expect(.init(phase: phase, hasModel: true), [.modelFailed(.modelFailed)], phase: phase)
        }
        expect(
            .init(phase: .problem, problem: .noSound, hasModel: true), [.modelFailed(.modelFailed)],
            phase: .problem, problem: .noSound)
    }

    @Test("Nothing about the model or a dismissal touches a take", arguments: [Pill.Phase.listening, .working])
    func take(phase: Pill.Phase) {
        let start = DictationReadiness(phase: phase, hasModel: true)
        for event in [DictationReadiness.Event.modelReady, .modelFailed(.modelDidntMatch), .dismissed] {
            expect(start, [event], phase: phase)
        }
    }

    @MainActor
    @Test(
        "Each real load reports, so a later choice makes Morse ready after a failed launch",
        arguments: [true, false])
    func realLoads(dismissed: Bool) async {
        let loader = FakeLoader()
        let models = SpeechModels(
            defaults: UserDefaults(suiteName: "morse-tests-\(UUID().uuidString)")!, loader: loader.load)
        var state = launch
        models.onLoad = { _ in
            { result in
                guard let event = DictationReadiness.Event(result) else { return }
                state = state.after(event)
                #expect(state.hasModel == (models.engine != nil))
            }
        }
        await loader.failCheck(.clean)
        await models.start()
        #expect(state.phase == .problem && state.problem == .modelDidntMatch)
        if dismissed { state = state.after(.dismissed) }

        await loader.fail(.multilingual)
        await models.choose(.multilingual)
        #expect(state.phase == .problem && state.problem == .modelFailed)
        if dismissed { state = state.after(.dismissed) }

        await models.choose(.verbatim)
        #expect(state.phase == .idle && state.problem == nil)

        await models.choose(.multilingual)
        #expect(models.failure != nil && state.phase == .idle)
    }

    @MainActor
    @Test("A load replaced by another choice says nothing")
    func replacedLoad() async {
        #expect(DictationReadiness.Event(.cancelled) == nil)
        let loader = FakeLoader()
        let models = SpeechModels(
            defaults: UserDefaults(suiteName: "morse-tests-\(UUID().uuidString)")!, loader: loader.load)
        var events: [DictationReadiness.Event] = []
        models.onLoad = { _ in
            { result in
                if let event = DictationReadiness.Event(result) { events.append(event) }
            }
        }
        await loader.hold(.clean)
        let first = Task { await models.start() }
        await loader.waitUntilStarted(.clean)
        await models.choose(.verbatim)
        await loader.release(.clean)
        await first.value
        #expect(events == [.modelReady])
    }
}

/// The app ends a task on screen when the session asks where the audio comes from.
@MainActor
@Suite struct DictationStartTests {
    private let fixture = ProviderFixture()
    private let folder = TestFolder()
    private let host = PressHost()

    private func session() -> DictationSession {
        let session = DictationSession(
            audio: DispatchQueue(label: "test"),
            speechModels: SpeechModels(defaults: fixture.defaults, loader: FakeLoader().load),
            providers: fixture.providers, words: UserWords(folder: folder.url))
        session.host = host
        return session
    }

    @Test("A press while an earlier take is still going, or without the microphone, never reaches the audio")
    func refused() {
        let busy = session()
        _ = busy.takes.begin()
        #expect(!busy.listen(front: nil))

        host.allowed = false
        let denied = session()
        #expect(!denied.listen(front: nil))
        #expect(!denied.busy)
        #expect(host.startedIn.isEmpty && host.phase == .idle)
    }

    @Test("A press that starts asks once, already listening, so the pill times the new take")
    func started() {
        let session = session()
        #expect(session.listen(front: nil))
        #expect(host.startedIn == [.listening])
        session.cancel()
        session.audio.sync {}
        #expect(!session.busy)
    }
}

@MainActor
private final class PressHost: DictationHost {
    var phase = Pill.Phase.idle
    var allowed = true
    var startedIn: [Pill.Phase] = []
    let howTo = ""
    let keepHistory = false
    var suggestedSpelling: FollowUp.Spelling?
    func micAllowed() -> Bool { allowed }
    func dictationSource() -> (any AudioSource)? {
        startedIn.append(phase)
        return QuietSource()
    }
    func showResult(problem: Problem?, status: String, landed: Bool) { phase = .idle }
    func beginDictation() -> Chat.Draft.Recording? { nil }
    func resetDictationKeys() {}
    func showPill() {}
    func fail(_ problem: Problem, detail: String?) { Issue.record("Unexpected failure") }
    func suggestSpelling(_ spelling: FollowUp.Spelling?) {}
    func showCopied(_ text: String, revision: Bool) {}
    func askForAccessibilityOnce() {}
    func writeDraft(_ text: String, from recording: Chat.Draft.Recording) {}
    func dictated() {}
    func listDictation(_ text: String, front: FrontApp?) {}
    func countDictation(_ count: DailyTotals.Dictation) {}
    func saveDictation() {}
}

private final class QuietSource: AudioSource {
    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    }
    func stop() {}
}
