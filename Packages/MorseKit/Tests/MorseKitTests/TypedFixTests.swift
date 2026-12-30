import MorseDictation
import Testing

@Suite struct TypedFixTests {
    @Test(
        "A name fixed by hand is found",
        arguments: [
            ("Ask Sara about the release.", "Ask Sarah about the release.", "Sara", "Sarah"),
            ("I use blood hacks every day", "I use Blood Hex every day", "blood hacks", "Blood Hex"),
            ("Open the app modal file", "Open the AppModel file", "app modal", "AppModel"),
            ("We run live kit here", "We run LiveKit here and more", "live kit", "LiveKit"),
            ("Send it to sree", "Send it to Sri", "sree", "Sri"),
            (" and tell priya now", " and tell Priya now", "priya", "Priya"),
        ])
    func found(pasted: String, now: String, heard: String, written: String) {
        let fix = FollowUp.typedFix(pasted: pasted, now: now)
        #expect(fix?.heard == heard)
        #expect(fix?.written == written)
    }

    @Test(
        "A change of mind, an ordinary word or anything unclear isn't",
        arguments: [
            ("Ask Sara about it", "Ask Sara about it"),
            ("Meet on Friday at noon", "Meet on Monday at noon"),
            ("Meet at 3pm on Friday", "Meet at 4pm on Friday"),
            ("Ask John about the release", "Ask Priya about the release"),
            ("I went to the store today", "I went to the shop today"),
            ("Its a good day today", "It's a good day today"),
            ("We ate. then we left", "We ate. Then we left"),
            ("Go to the store today", "Go to the Apple store today"),
            ("Go to the Apple store today", "Go to the store today"),
            ("Ask Sara about the release", "Ask Sarah about the launch"),
            ("Ask Sara about the release", ""),
            ("Send it to sree", "Send it to Sri tomorrow"),
            ("Sara", "Sarah"),
        ])
    func left(pasted: String, now: String) {
        #expect(FollowUp.typedFix(pasted: pasted, now: now) == nil)
    }
}
