import MorseText
import Testing

struct SettingsPresentationTests {
    @Test func sidebarUsesSavedPageIDs() {
        #expect(SettingsPresentation.sidebar.map { $0.0 } == ["home", "meetings", "words", "insights"])
        #expect(SettingsPresentation.sidebar.map { $0.1 } == ["Dictation", "Meetings", "Dictionary", "Insights"])
        #expect(SettingsPresentation.footer.map { $0.0 } == ["settings"])
    }

    @Test func dictionaryForm() {
        let items = SettingsPresentation.word
        #expect(items.map(\.id) == [.spoken, .spelling, .add])
        #expect(items.map(\.label) == ["You say", "Write", "Add"])
        #expect(SettingsPresentation.label(.vocabulary) == "Dictionary")
        #expect(SettingsPresentation.duplicate("café") == "\"café\" is already in your words.")
        #expect(SettingsPresentation.label(.invalid).contains("arrow"))
    }

    @Test func addNeedsBothAPhraseAndASpelling() {
        #expect(!SettingsPresentation.wordReady(said: " \t ", written: "Morse"))
        #expect(!SettingsPresentation.wordReady(said: "morse", written: "  "))
        #expect(SettingsPresentation.wordReady(said: " use effect ", written: "useEffect"))
    }
}
