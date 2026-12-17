import SwiftUI

#if DEBUG
    import MorseCore

    /// Debug only. The daily counts Home's snapshots show (board frames H1 and H3, spec #251).
    extension SnapshotDriver {
        /// Board frame H1's numbers: 152 words a minute, 9,480 words this week (up 18% from
        /// 8,034), 318 code names spelled right, and 107 days of tape with weekends mostly off.
        static var madeUpTotals: DailyTotals {
            var totals = DailyTotals()
            let today = Calendar.current.startOfDay(for: .now).addingTimeInterval(9 * 3600)
            // The board's last two weeks, today last; 0 is a day off.
            let lastTwoWeeks = [1420, 1310, 0, 420, 1580, 1240, 2064, 2040, 1880, 0, 0, 2260, 2200, 1100]
            // Before them, a fixed made-up autumn: a light day, a heavy one, or a day off.
            var seed = 4211
            var days = (14...106).reversed().map { daysAgo -> (Int, Int, Int) in
                seed = seed * 16807 % 2_147_483_647
                let roll = seed % 100
                let words = roll < 30 ? 0 : roll < 45 ? 160 + roll * 7 : 700 + roll * 17
                return (daysAgo, words, 0)
            }
            days += lastTwoWeeks.enumerated().map { (13 - $0.offset, $0.element, $0.offset >= 7 ? 70 : 0) }
            for (daysAgo, words, codeNames) in days where words > 0 {
                let thisWeek = daysAgo < 7
                totals.add(
                    madeUpDictation(
                        words: words, seconds: thisWeek ? Double(words) * 60 / 152 : 0,
                        codeNames: daysAgo == 0 ? 38 : codeNames),
                    at: Calendar.current.date(byAdding: .day, value: -daysAgo, to: today) ?? today)
            }
            return totals
        }

        /// Board frame H3: the first day, 212 words in under 2 minutes of talking.
        static var firstDayTotals: DailyTotals {
            var totals = DailyTotals()
            totals.add(madeUpDictation(words: 212, seconds: 80, codeNames: 0))
            return totals
        }

        private static func madeUpDictation(words: Int, seconds: Double, codeNames: Int) -> DailyTotals.Dictation {
            DailyTotals.Dictation(
                text: Array(repeating: "word", count: words).joined(separator: " "), seconds: seconds,
                changes: (0..<codeNames).map { Change(source: "code-files", range: $0..<($0 + 1)) },
                bundleID: "com.mitchellh.ghostty", secureInput: false, passwordField: false)
        }
    }
#endif
