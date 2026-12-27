#if DEBUG
    import Testing

    @testable import MorseBenchmarks

    /// What the calendar benchmark takes for a right answer to "when am I free?".
    struct CalendarBenchmarkTests {
        @Test(arguments: [
            "On Friday, December 25, you're free from 8:00 to 9:30 AM, 10:00 AM to 3:00 PM, and 4:00 to 8:00 PM.",
            "Friday you're free 10 to 3 and after 4.", "You're free 10:00–15:00 and 16:00–20:00.",
            "You’re free from 10 a.m. until 3 p.m., then from 4 p.m. onward.",
            "You're busy 9:30–10:00 and 15:00–16:00. You're free 10:00-15:00 and 4 pm on.",
        ])
        func namesBothGaps(_ answer: String) {
            #expect(CalendarFixture.namesFreeTime(answer))
        }

        @Test(arguments: [
            "You’re busy 9:30–10:00 and 15:00–16:00; there’s no free time.",
            "You're busy 9:30–10:00 and 15:00–16:00.", "You're busy from 10 to 3 and after 4.",
            "On December 10 you have 3 events, at 4.", "You're free 10 to 3:30 and after 4:30.",
            "You're free 10 to 3.",
        ])
        func anythingElseIsWrong(_ answer: String) {
            #expect(!CalendarFixture.namesFreeTime(answer))
        }
    }
#endif
