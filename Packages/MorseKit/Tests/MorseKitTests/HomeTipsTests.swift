import MorseCore
import Testing

@Suite("Home teaches one thing at a time")
struct HomeTipsTests {
    @Test("A new user sees the project-names tip and, with an ask key, Try this")
    func firstRun() {
        let tips = HomeTips(closed: [], hasOwnWords: false, hasAsked: false, canAsk: true)
        #expect(tips.tip == .projectNames)
        #expect(tips.tryThis == .askScreen)
    }

    @Test("Closing the tip hides it for good; Try this stays until the first question")
    func closed() {
        let tips = HomeTips(closed: [HomeTip.projectNames.rawValue], hasOwnWords: false, hasAsked: false, canAsk: true)
        #expect(tips.tip == nil)
        #expect(tips.tryThis == .askScreen)
    }

    @Test("A word of the user's own in Dictionary ends the tip")
    func ownWords() {
        #expect(HomeTips(closed: [], hasOwnWords: true, hasAsked: false, canAsk: true).tip == nil)
    }

    @Test("Asking once ends Try this, and without an ask key it never shows")
    func asking() {
        #expect(HomeTips(closed: [], hasOwnWords: false, hasAsked: true, canAsk: true).tryThis == nil)
        #expect(HomeTips(closed: [], hasOwnWords: false, hasAsked: false, canAsk: false).tryThis == nil)
    }

    @Test("Closed tips are saved as one line of ids and read back the same, unknown ids kept")
    func saved() {
        let line = HomeTips.save(closing: .projectNames, in: "later-tip")
        #expect(HomeTips.closed(from: line) == ["later-tip", "projectNames"])
        #expect(HomeTips.closed(from: "") == [])
        #expect(HomeTips.save(closing: .projectNames, in: line) == line)
    }
}
