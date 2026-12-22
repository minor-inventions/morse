import MorseDictation
import MorseShell
import Testing

struct PillRecoveryTests {
    @Test func shortcuts() {
        #expect(PillRecovery(.transcribeFailed, hold: "Fn", tap: "F5").detail == "Hold Fn to dictate again.")
        #expect(PillRecovery(.transcribeFailed, tap: "F5").detail == "Tap F5 to dictate again.")
        #expect(PillRecovery(.transcribeFailed, tap: "").detail == "Start a new dictation.")
        #expect(PillRecovery(.transcribeFailed).action == nil)
    }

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
