import Testing

@testable import MorseDictation

@Suite struct SpokenNumberOverflowTests {
    private static let large = "nine " + String(repeating: "hundred ", count: 6) + "million"

    @Test(arguments: [
        String(repeating: "hundred ", count: 10),
        String(repeating: "hundred ", count: 6) + "billion",
        large + " " + large,
        large + " one " + String(repeating: "hundred ", count: 9),
    ])
    func rejectsOverflow(_ words: String) {
        let draft = "Send \(words) files"
        #expect(MeaningGuard.change(from: draft, to: "Send files.") == .numbers)
        #expect(MeaningGuard.change(from: "Send files", to: draft) == .numbers)
        #expect(MeaningGuard.change(from: draft, to: draft + ".") == .numbers)
        #expect(!LocalRevision.preservesFacts(draft, "Send files.", request: "Polish this"))
        #expect(!LocalRevision.preservesFacts("Send files", draft, request: "Polish this"))
        #expect(!LocalRevision.preservesFacts("Send files", "Send files.", request: draft))
    }

    @Test func acceptsRepresentableSum() {
        #expect(MeaningGuard.change(from: Self.large + " one", to: "9000000000000000001") == nil)
    }
}
