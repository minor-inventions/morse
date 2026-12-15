import Foundation
import MorseCore
import Testing

@Suite("Home's last 7 days")
struct WeekSummaryTests {
    // 2027-01-15 20:00 UTC, a Friday: noon in Los Angeles.
    let now = Date(timeIntervalSince1970: 1_800_043_200)
    let hour: TimeInterval = 3600
    let day: TimeInterval = 86400

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func said(_ words: Int, in app: String, _ id: String?, at date: Date, answer: String? = nil, n: Int)
        -> RecentDictations.Entry
    {
        let text = Array(repeating: "word", count: words).joined(separator: words.isMultiple(of: 2) ? " " : "\n ")
        return .init(id: n, text: text, app: app, bundleID: id, date: date, answer: answer)
    }

    /// 41 dictations in the last week, 3,412 words: Ghostty 18, Slack 9, Claude 7, Mail 4,
    /// and three in apps that only count toward the totals.
    private var week: [RecentDictations.Entry] {
        var entries: [RecentDictations.Entry] = []
        var n = 0
        func add(_ count: Int, _ app: String, _ id: String?, at date: (Int) -> Date) {
            for i in 0..<count {
                n += 1
                entries.append(said(80, in: app, id, at: date(i), n: n))
            }
        }
        // Today (this morning, Los Angeles time): 6.
        add(4, "Ghostty", "com.mitchellh.ghostty") { now - Double($0 + 1) * 600 }
        add(2, "Slack", "com.tinyspeck.slackmacgap") { now - 3 * hour - Double($0) * 60 }
        // Earlier this week.
        add(14, "Ghostty", "com.mitchellh.ghostty") { now - day - Double($0) * hour }
        add(7, "Slack", "com.tinyspeck.slackmacgap") { now - 2 * day - Double($0) * hour }
        add(7, "Claude", "com.anthropic.claudefordesktop") { now - 3 * day - Double($0) * hour }
        add(4, "Mail", "com.apple.mail") { now - 4 * day - Double($0) * hour }
        add(2, "Notes", "com.apple.Notes") { now - 5 * day - Double($0) * hour }
        add(1, "TextEdit", "com.apple.TextEdit") { _ in now - 6 * day }
        // 41 × 80 = 3,280; two longer ones make 3,412.
        entries[0] = said(146, in: "Ghostty", "com.mitchellh.ghostty", at: entries[0].date, n: entries[0].id)
        entries[1] = said(146, in: "Ghostty", "com.mitchellh.ghostty", at: entries[1].date, n: entries[1].id)
        return entries
    }

    @Test("Words, dictations, today and the top four apps come from the last 7 days of dictations")
    func counts() throws {
        var entries = week
        entries.append(said(500, in: "Ghostty", "com.mitchellh.ghostty", at: now - 60, answer: "Yes", n: 900))
        entries.append(said(500, in: "Slack", "com.tinyspeck.slackmacgap", at: now - 8 * day, n: 901))
        let summary = try #require(WeekSummary(entries, now: now, calendar: calendar))
        #expect(summary.words == 3412)
        #expect(summary.dictations == 41)
        #expect(summary.today == 6)
        #expect(summary.apps.map(\.name) == ["Ghostty", "Slack", "Claude", "Mail"])
        #expect(summary.apps.map(\.count) == [18, 9, 7, 4])
    }

    @Test("Today starts at midnight where the user is, not 24 hours ago")
    func midnight() throws {
        let lastNight = now - 12 * hour - 60  // 11:59 PM yesterday in Los Angeles
        let entries = [
            said(3, in: "Mail", "com.apple.mail", at: now - 12 * hour + 60, n: 1),
            said(3, in: "Mail", "com.apple.mail", at: lastNight, n: 2),
        ]
        let summary = try #require(WeekSummary(entries, now: now, calendar: calendar))
        #expect(summary.today == 1)
        #expect(summary.dictations == 2)
    }

    @Test("Apps with the same count rank by most recent; one app keeps its latest name")
    func ties() throws {
        let entries = [
            said(1, in: "Notes", "com.apple.Notes", at: now - 50, n: 1),
            said(1, in: "Mail", "com.apple.mail", at: now - 40, n: 2),
            said(1, in: "Old Notes", "com.apple.Notes", at: now - 300, n: 3),
            said(1, in: "Mail", "com.apple.mail", at: now - 400, n: 4),
            said(1, in: "", nil, at: now - 30, n: 5),
            said(1, in: "Browser", nil, at: now - 20, n: 6),
        ]
        let summary = try #require(WeekSummary(entries, now: now, calendar: calendar))
        #expect(summary.apps.map(\.name) == ["Mail", "Notes", "Browser"])
        #expect(summary.dictations == 6)
    }

    @Test("Nothing said in the last 7 days gives no summary, so Home shows no zeros")
    func empty() {
        #expect(WeekSummary([], now: now, calendar: calendar) == nil)
        let old = [said(10, in: "Mail", "com.apple.mail", at: now - 8 * day, n: 1)]
        #expect(WeekSummary(old, now: now, calendar: calendar) == nil)
        let questions = [said(10, in: "Mail", "com.apple.mail", at: now, answer: "Sure", n: 1)]
        #expect(WeekSummary(questions, now: now, calendar: calendar) == nil)
    }
}
