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
            ("Ask Jon about it", "Ask John about it", "Jon", "John"),
            ("Ask OBrien about it", "Ask O'Brien about it", "OBrien", "O'Brien"),
            ("Push it to github today", "Push it to GitHub today", "github", "GitHub"),
            ("Ask Catherine about it", "Ask Katherine about it", "Catherine", "Katherine"),
            ("Ask Steven about it", "Ask Stephen about it", "Steven", "Stephen"),
            ("Ask Ann about it", "Ask Anne about it", "Ann", "Anne"),
            ("Ask Jose about it", "Ask José about it", "Jose", "José"),
            ("Ask Brian about it", "Ask Bryan about it", "Brian", "Bryan"),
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
            // Another person, place or meaning.
            ("Ask Tim about it", "Ask Tom about it"),
            ("Ask Mary about it", "Ask Gary about it"),
            ("Ask Kate about it", "Ask Nate about it"),
            ("Ask John about it", "Ask Joan about it"),
            ("Ask Eric about it", "Ask Erica about it"),
            ("Ask Christian about it", "Ask Christine about it"),
            ("We fly to London soon", "We fly to Boston soon"),
            ("We fly to Austria soon", "We fly to Australia soon"),
            ("Meet at two PM today", "Meet at two AM today"),
            ("Dear Mr Lee today", "Dear Ms Lee today"),
            ("Made in USA today", "Made in USB today"),
            ("Ask Lisa about it", "Ask Liza about it"),
            ("Ask Seth about it", "Ask Set about it"),
            ("Ask Dan Martin about it", "Ask Don Morton about it"),
            ("Call getData in there", "Call getDate in there"),
            ("Call loadItem in there", "Call loadTeam in there"),
            // Grammar.
            ("Ask Johns team today", "Ask John's team today"),
            ("Ask Sarahs team today", "Ask Sarah’s team today"),
            ("In James house today", "In James's house today"),
            ("At the Smiths house today", "At the Smith's house today"),
            ("Then Im off today", "Then I'm off today"),
            // Only the capital, or half typed.
            ("Go to the store today", "Go to The store today"),
            ("I will go today", "I Will go today"),
            ("Yes we can do it", "Yes we CAN do it"),
            ("milk\neggs\nbread", "milk\nEggs\nbread"),
            ("tell priya now", "tell Priya now"),
            ("the red house here", "the Red House here"),
            ("Ask Sara about it", "Ask Sar about it"),
            ("Ask Jane about it", "Ask Jan about it"),
            ("Ask Sara about it", "Ask Sara H about it"),
        ])
    func left(pasted: String, now: String) {
        #expect(FollowUp.typedFix(pasted: pasted, now: now) == nil)
    }
}
