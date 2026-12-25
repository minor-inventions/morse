import Foundation
import MorseDictation
import MorseShell
import MorseSpeech
import Testing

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
