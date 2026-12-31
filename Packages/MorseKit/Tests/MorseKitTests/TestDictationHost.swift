import MorseAudio
import MorseContext
import MorseDictation
import MorseModels
import MorseShell
import Testing

@MainActor
final class TestDictationHost: DictationHost {
    weak var session: DictationSession?
    var phase = Pill.Phase.working {
        didSet { session?.phaseChanged(to: phase) }
    }
    let howTo = ""
    let keepHistory = true
    var allowed = false
    func micAllowed() -> Bool { allowed }
    var source: (any AudioSource)?
    var startedIn: [Pill.Phase] = []
    func dictationSource() -> (any AudioSource)? {
        startedIn.append(phase)
        return source
    }
    var keyResets = 0
    func resetDictationKeys() { keyResets += 1 }
    func showPill() {}
    func fail(_ problem: Problem, detail: String?) { Issue.record("Unexpected failure") }
    var suggestedSpelling: FollowUp.Spelling?
    func suggestSpelling(_ spelling: FollowUp.Spelling?) { suggestedSpelling = spelling }
    func showCopied(_ text: String, revision: Bool) { Issue.record("Unexpected clipboard preview") }
    var expectedProblem: Problem?
    var reportedProblem: Problem?
    func showResult(problem: Problem?, status: String, landed: Bool) {
        reportedProblem = problem
        #expect(problem == expectedProblem && !landed)
        phase = .idle
    }
    func askForAccessibilityOnce() { Issue.record("Unexpected paste") }
    func dictated() {}
    func listDictation(_ text: String, front: FrontApp?) { Issue.record("Unexpected history entry") }
    func countDictation(_ count: DailyTotals.Dictation) { Issue.record("Unexpected count") }
    func saveDictation() { Issue.record("Unexpected save") }
}
