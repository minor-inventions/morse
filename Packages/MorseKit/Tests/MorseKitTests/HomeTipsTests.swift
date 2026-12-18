import Testing

@testable import MorseShell

@Suite("Home teaches one thing at a time")
struct HomeTipsTests {
    @Test("A new user sees the project-names tip until they close it")
    func closed() {
        #expect(HomeTips(closed: [], hasOwnWords: false).tip == .projectNames)
        #expect(HomeTips(closed: [HomeTip.projectNames.rawValue], hasOwnWords: false).tip == nil)
    }

    @Test("A word of the user's own in Dictionary ends the project-names tip")
    func ownWords() {
        #expect(HomeTips(closed: [], hasOwnWords: true).tip == nil)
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
