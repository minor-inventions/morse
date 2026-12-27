import Testing

@testable import MorseDictation
@testable import MorseSpeech

@Suite struct SpokenFormLimitTests {
    @Test func rejectsExcessPartsBeforeExpansion() {
        let name = String(repeating: "URLSession", count: 64)
        #expect(SpokenForms.saidForms(name).isEmpty)
        #expect(SpokenForms.words(symbols: [name + ".start"]).entries.isEmpty)
    }

    @Test func dottedNamesRespectLengthLimit() {
        let name = String(repeating: "a", count: SpokenForms.longestName) + ".start"
        #expect(SpokenForms.words(symbols: [name]).entries.isEmpty)
    }

    @Test func preservesOrderAndIncludesTrailingParts() {
        let entries = SpokenForms.words(symbols: ["URL.API.SDK.start"]).entries
        #expect(
            entries.map(\.said) == [
                "url dot api dot sdk dot start",
                "url dot api dot s d k dot start",
                "url dot a p i dot sdk dot start",
                "url dot a p i dot s d k dot start",
            ])
        #expect(SpokenForms.words(symbols: ["URL.API.SDK."]).entries.isEmpty)
    }
}
