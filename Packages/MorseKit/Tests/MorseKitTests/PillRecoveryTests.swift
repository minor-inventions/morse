import MorseDictation
import MorseShell
import Testing

struct PillRecoveryTests {
    @Test(arguments: [
        Problem.privatePasteNotAllowed, .privatePasteStopped, .micInterrupted(copied: false), .copyFailed,
    ])
    func noPaste(problem: Problem) {
        let notice = PillRecovery(problem)
        #expect(!notice.pasteHint)
        #expect(!(notice.detail ?? "").contains("⌘V"))
        #expect(notice.action == problem.fix?.action)
    }

    @Test func outcomes() {
        #expect(PillRecovery(.pasteAppChanged).pasteHint)
        #expect(PillRecovery(.micInterrupted(copied: true)).title == "Partial text copied")
        #expect(PillRecovery(.micInterrupted(copied: false)).title == "Nothing copied")
        #expect(PillRecovery(.privatePasteNotAllowed).title == "Nothing copied or pasted")
        #expect(PillRecovery(.pasteNotAllowed).title == "Copied instead")
        #expect(PillRecovery(.privatePasteNotAllowed).action == .accessibility)
        #expect(PillRecovery(.micNotAllowed).action == .microphone)
        #expect(PillRecovery(.cleanup("Check your key")).action == .morseSettings("cleanup"))
    }
}
