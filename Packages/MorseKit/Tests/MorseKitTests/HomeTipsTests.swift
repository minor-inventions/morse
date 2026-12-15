import MorseCore
import Testing

@Suite("Home teaches one thing at a time")
struct HomeTipsTests {
    @Test("A new user with an ask key sees asking first, then the project names")
    func order() {
        #expect(HomeTips(closed: [], hasOwnWords: false, hasAsked: false, canAsk: true).tip == .askScreen)
        #expect(HomeTips(closed: [], hasOwnWords: false, hasAsked: true, canAsk: true).tip == .projectNames)
        #expect(HomeTips(closed: [], hasOwnWords: false, hasAsked: false, canAsk: false).tip == .projectNames)
    }

    @Test("Closing a tip hides it for good and shows the next")
    func closed() {
        let one = HomeTips(closed: [HomeTip.askScreen.rawValue], hasOwnWords: false, hasAsked: false, canAsk: true)
        #expect(one.tip == .projectNames)
        let both = HomeTips(
            closed: [HomeTip.askScreen.rawValue, HomeTip.projectNames.rawValue], hasOwnWords: false,
            hasAsked: false, canAsk: true)
        #expect(both.tip == nil)
    }

    @Test("A word of the user's own in Dictionary ends the project-names tip")
    func ownWords() {
        #expect(HomeTips(closed: [], hasOwnWords: true, hasAsked: true, canAsk: true).tip == nil)
        #expect(HomeTips(closed: [], hasOwnWords: true, hasAsked: false, canAsk: true).tip == .askScreen)
    }

    @Test("The tip sits at the column's foot, else after the first day, else in the empty page")
    func place() {
        #expect(HomeTips.place(hasEntries: true, columnShown: true, searching: false) == .column)
        #expect(HomeTips.place(hasEntries: true, columnShown: false, searching: false) == .afterFirstDay)
        #expect(HomeTips.place(hasEntries: false, columnShown: false, searching: false) == .empty)
        #expect(HomeTips.place(hasEntries: false, columnShown: true, searching: false) == .empty)
    }

    @Test("Searching or filtering hides the tip, so it never sits among results")
    func searching() {
        #expect(HomeTips.place(hasEntries: true, columnShown: true, searching: true) == nil)
        #expect(HomeTips.place(hasEntries: true, columnShown: false, searching: true) == nil)
    }

    @Test("Closed tips are saved as one line of ids and read back the same, unknown ids kept")
    func saved() {
        let line = HomeTips.save(closing: .projectNames, in: "later-tip")
        #expect(HomeTips.closed(from: line) == ["later-tip", "projectNames"])
        #expect(HomeTips.closed(from: "") == [])
        #expect(HomeTips.save(closing: .projectNames, in: line) == line)
    }
}
