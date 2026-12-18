import SwiftUI

#if DEBUG
    import AppKit
    import MorseCore
    import MorseShell

    /// Debug only. Insights with little data (#278), every new user's first week: the page, Home,
    /// the menu bar popover and both share cards, light and dark, as `sparse-<state>[-<surface>][-dark].png`.
    /// `first-week` is Savi's own counts on 16 Dec: 3,853 words over 4 days, 38 s of it timed.
    extension SnapshotDriver {
        /// One day: words, dictations, and how many of its words were timed over how many seconds.
        private typealias Day = (daysAgo: Int, words: Int, dictations: Int, seconds: Double, timedWords: Int)

        private static let savisWeek: [Day] = [
            (6, 661, 16, 0, 0), (2, 1981, 49, 0, 0), (1, 498, 13, 0, 0), (0, 713, 33, 38.2, 107),
        ]
        /// The same days with every word timed, at about 148 words a minute.
        private static var timedWeek: [Day] {
            savisWeek.map { ($0.daysAgo, $0.words, $0.dictations, Double($0.words) * 60 / 148, $0.words) }
        }
        /// The apps Savi's week went to, in its proportions (62, 29, 13, 2, 1), interleaved.
        private static let sparseApps: [(name: String, id: String, count: Int)] = [
            ("Claude", "com.anthropic.claudefordesktop", 62), ("T3 Code (Beta)", "com.t3tools.t3code", 29),
            ("ChatGPT", "com.openai.chat", 13), ("Universal Control", "com.apple.universalcontrol", 2),
            ("TextEdit", "com.apple.TextEdit", 1),
        ]

        /// The states the issue lists: a first day with nothing timed, Savi's first week without
        /// and with a speed, a second week with no code names, and a week with no apps known.
        private static var sparseStates: [(name: String, totals: DailyTotals)] {
            let weekBefore: [Day] = [(13, 900, 9, 365, 900), (12, 1420, 15, 576, 1420), (9, 700, 8, 284, 700)]
            return [
                ("first-day", sparseTotals([(0, 212, 5, 0, 0)])),
                ("first-week", sparseTotals(savisWeek)),
                ("first-week-speed", sparseTotals(timedWeek)),
                ("zero-row", sparseTotals(weekBefore + timedWeek)),
                ("no-apps", sparseTotals(savisWeek, apps: false)),
            ]
        }

        private static func sparseTotals(_ days: [Day], apps: Bool = true) -> DailyTotals {
            var totals = DailyTotals()
            let today = Calendar.current.startOfDay(for: .now).addingTimeInterval(9 * 3600)
            let ids = (0..<62).flatMap { round in sparseApps.filter { round < $0.count }.map(\.id) }
            var next = (0..<4).flatMap { _ in ids }.makeIterator()
            for day in days {
                let date = Calendar.current.date(byAdding: .day, value: -day.daysAgo, to: today) ?? today
                // The timed words go in the day's first dictations, the rest spread over the others.
                let timed = day.timedWords == 0 ? 0 : max(1, day.dictations * day.timedWords / day.words)
                for part in 0..<day.dictations {
                    let isTimed = part < timed
                    let pool = isTimed ? day.timedWords : day.words - day.timedWords
                    let count = isTimed ? timed : day.dictations - timed
                    let words = pool / count + (part == 0 || part == timed ? pool % count : 0)
                    let text = Array(repeating: "word", count: words).joined(separator: " ")
                    let dictation = DailyTotals.Dictation(
                        text: text, seconds: isTimed ? day.seconds / Double(timed) : 0, changes: [],
                        bundleID: apps ? next.next() : nil, secureInput: false, passwordField: false)
                    totals.add(dictation, at: date.addingTimeInterval(Double(part * 300)))
                }
            }
            return totals
        }

        func shootSparse(_ window: NSWindow, into folder: URL) async {
            let real = (model.recent, model.totals)
            defer {
                model.showForSnapshot(recent: real.0, totals: real.1)
                NSApp.appearance = nil
            }
            // History names the apps the counts went to.
            var names = RecentDictations()
            for app in Self.sparseApps {
                names.add("Sounds good.", app: app.name, bundleID: app.id, at: .now.addingTimeInterval(-3600))
            }
            for state in Self.sparseStates {
                let base = folder.appendingPathComponent("sparse-\(state.name)")
                for (name, style) in [("", ShareCard.Style.terminal), ("-paper", .paper)] {
                    if let card = ShareCard(state.totals), let png = ShareImage.png(card, style: style) {
                        try? png.write(to: URL(fileURLWithPath: base.path + "-card\(name).png"))
                    }
                }
                for (dark, appearance) in [("", NSAppearance.Name.aqua), ("-dark", .darkAqua)] {
                    NSApp.appearance = NSAppearance(named: appearance)
                    model.showForSnapshot(recent: names, totals: state.totals)
                    for (surface, page) in [("", MainView.Page.insights), ("-home", .home)] {
                        AppDefaults.shared.set(page.rawValue, forKey: MainWindow.pageKey)
                        try? await Task.sleep(for: .milliseconds(600))
                        save(window, to: URL(fileURLWithPath: base.path + "\(surface)\(dark).png"))
                    }
                    await shootPopover(URL(fileURLWithPath: base.path + "-popover\(dark).png"))
                }
            }
            // A window too narrow for the page's two columns: the apps go under the tape.
            let size = window.contentLayoutRect.size
            NSApp.appearance = NSAppearance(named: .aqua)
            model.showForSnapshot(recent: names, totals: Self.sparseStates[1].totals)
            AppDefaults.shared.set(MainView.Page.insights.rawValue, forKey: MainWindow.pageKey)
            window.setContentSize(NSSize(width: window.contentMinSize.width, height: size.height))
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("sparse-first-week-narrow.png"))
            window.setContentSize(size)
            try? await Task.sleep(for: .milliseconds(300))
        }
    }
#endif
