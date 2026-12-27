import Testing

@testable import MorseDictation

@Suite struct RevisionQuantityTests {
    @Test func oneRequestedValueCanReplaceOnlyOneQuantity() throws {
        let draft = "Ship 12 boxes Friday at 5."
        let request = try #require(LocalRevision.request("Morse, change the time to 6"))
        func validate(_ reply: String) -> String? {
            LocalRevision.validate(reply, draft: draft, request: request, place: .prose)
        }
        #expect(validate("Ship boxes Friday at 6.") == nil)
        #expect(validate("Ship 6 boxes Friday at 6.") == nil)
        #expect(validate("Ship 12 boxes Friday at 6.") == "Ship 12 boxes Friday at 6.")
    }

    @Test func separatelyRequestedReplacementsCanMatch() {
        let reply = "Ship 6 boxes Friday at 6."
        let checked = LocalRevision.validate(
            reply, draft: "Ship 12 boxes Friday at 5.", request: "Change the count to six and the time to 6",
            place: .prose)
        #expect(checked == reply)
    }
}
