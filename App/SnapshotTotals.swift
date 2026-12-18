import SwiftUI

#if DEBUG
    import MorseSpeech
    import MorseShell

    /// Debug only. The daily counts Home's snapshots show (board frames H1 and H3, spec #251).
    extension SnapshotDriver {
        /// Board frame H1's numbers: 152 words a minute, 9,480 words this week (up 18% from
        /// 8,034), 318 code names spelled right, and 107 days of tape with weekends mostly off.
        static var madeUpTotals: DailyTotals { madeUp(passing: nil) }

        /// Board frame P5: the same weeks with a quieter autumn, so today's 1,100 words take
        /// the total past 100,000 (to about 100,214).
        static var milestoneTotals: DailyTotals { madeUp(passing: 100_000) }

        /// The board's days; with `passing`, the autumn scaled so the total reaches it today.
        private static func madeUp(passing milestone: Int?) -> DailyTotals {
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
            if let milestone {
                let autumn = days.reduce(0) { $0 + $1.1 }
                let rest = lastTwoWeeks.reduce(0, +)
                let scale = Double(milestone - rest + 214) / Double(autumn)
                days = days.map { ($0.0, Int((Double($0.1) * scale).rounded()), $0.2) }
            }
            days += lastTwoWeeks.enumerated().map { (13 - $0.offset, $0.element, $0.offset >= 7 ? 70 : 0) }
            // About 100 words a dictation (88 before this week, so P1's Tue 8 Dec has 14); this
            // week's go to the apps board frame P1 lists.
            var apps = madeUpApps.makeIterator()
            for (daysAgo, words, codeNames) in days where words > 0 {
                let thisWeek = daysAgo < 7
                let split = max(1, words / (thisWeek ? 100 : 88))
                let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: today) ?? today
                for part in 0..<split {
                    let share = words / split + (part == 0 ? words % split : 0)
                    totals.add(
                        madeUpDictation(
                            words: share, seconds: thisWeek ? Double(share) * 60 / 152 : 0,
                            codeNames: part > 0 ? 0 : daysAgo == 0 ? 38 : codeNames,
                            app: thisWeek ? apps.next() ?? ghostty : ghostty),
                        at: date.addingTimeInterval(Double(part * 600)))
                }
            }
            return totals
        }

        /// Board frame P3: three days in, 2,630 words and too little talking for a speed. The
        /// first day is light, a dot at the very start of the line, so its tip has the least room.
        static var firstWeekTotals: DailyTotals {
            var totals = DailyTotals()
            let today = Calendar.current.startOfDay(for: .now).addingTimeInterval(9 * 3600)
            for (daysAgo, words, count) in [(2, 240, 3), (1, 1980, 20), (0, 410, 4)] {
                let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: today) ?? today
                var apps = madeUpApps.makeIterator()
                for part in 0..<count {
                    let share = words / count + (part == 0 ? words % count : 0)
                    totals.add(
                        madeUpDictation(words: share, seconds: 1, codeNames: 0, app: apps.next() ?? ghostty),
                        at: date.addingTimeInterval(Double(part * 600)))
                }
            }
            return totals
        }

        static let ghostty = "com.mitchellh.ghostty"
        /// Board frame P1's apps, in its proportions (41, 22, 15, 12, 6), interleaved.
        private static var madeUpApps: [String] {
            let counts = [
                (ghostty, 41), ("com.anthropic.claudefordesktop", 22), ("com.todesktop.230313mxl3scf", 15),
                ("com.tinyspeck.slackmacgap", 12), ("com.apple.mail", 6),
            ]
            return (0..<41).flatMap { round in counts.filter { round < $0.1 }.map(\.0) }
        }

        /// Board frame H3: the first day, 212 words in under 2 minutes of talking.
        static var firstDayTotals: DailyTotals {
            var totals = DailyTotals()
            totals.add(madeUpDictation(words: 212, seconds: 80, codeNames: 0))
            return totals
        }

        private static func madeUpDictation(words: Int, seconds: Double, codeNames: Int, app: String = ghostty)
            -> DailyTotals.Dictation
        {
            DailyTotals.Dictation(
                text: Array(repeating: "word", count: words).joined(separator: " "), seconds: seconds,
                changes: (0..<codeNames).map { Change(source: "code-files", range: $0..<($0 + 1)) },
                bundleID: app, secureInput: false, passwordField: false)
        }
    }
#endif
