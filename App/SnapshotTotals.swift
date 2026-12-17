import SwiftUI

#if DEBUG
    import MorseCore

    /// Debug only. The daily counts Home's snapshots show (board frames H1 and H3, spec #251).
    extension SnapshotDriver {
        /// Board frame H1's numbers: 152 words a minute, 9,480 words this week (up 18% from
        /// 8,034), 318 code names spelled right.
        static var madeUpTotals: DailyTotals {
            var totals = DailyTotals()
            let today = Calendar.current.startOfDay(for: .now).addingTimeInterval(9 * 3600)
            let thisWeek = [(0, 1100, 40), (1, 1500, 50), (2, 1700, 60), (4, 2100, 70), (5, 1580, 48), (6, 1500, 50)]
            let lastWeek = [(7, 1200, 0), (8, 1300, 0), (9, 1134, 0), (10, 1500, 0), (11, 1400, 0), (12, 1500, 0)]
            for (daysAgo, words, codeNames) in thisWeek + lastWeek {
                totals.add(
                    madeUpDictation(words: words, seconds: Double(words) * 60 / 152, codeNames: codeNames),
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
