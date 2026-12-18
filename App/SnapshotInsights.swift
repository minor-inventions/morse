import SwiftUI

#if DEBUG
    import AppKit
    import MorseCore
    import MorseShell

    /// Debug only. The Insights page in board frames P1–P5 (spec #251): `insights-said`
    /// (pointing at the day 8 days back, P1), `insights-said-dark` (P2), `insights-first-week`
    /// (P3, pointing at its first day, whose tip must stay clear of the sidebar), `insights-empty` (P4) and `insights-milestone` (P5, the day the total passes
    /// 100,000), the spread in a 1500-point window (`insights-wide-*`), the narrowest window
    /// (`insights-narrow-*`), then the sparse states
    /// (`SnapshotSparse.swift`). The real counts are put back after.
    extension SnapshotDriver {
        func shootInsights(_ window: NSWindow, into folder: URL) async {
            let real = (model.recent, model.totals)
            defer {
                model.showForSnapshot(recent: real.0, totals: real.1)
                model.snapshotInsightsDay = nil
                NSApp.appearance = nil
            }
            // History names the apps the made-up counts went to.
            var made = Self.madeUp
            for (app, id) in [("Claude", "com.anthropic.claudefordesktop"), ("Cursor", "com.todesktop.230313mxl3scf")] {
                made.add("Sounds good.", app: app, bundleID: id, at: .now.addingTimeInterval(-3600))
            }
            let today = Calendar.current.startOfDay(for: .now)
            let pointed = Calendar.current.date(byAdding: .day, value: -8, to: today)
            let firstDay = Calendar.current.date(byAdding: .day, value: -2, to: today)
            for (state, appearance, totals, day) in [
                ("said", NSAppearance(named: .aqua), Self.madeUpTotals, pointed),
                ("said-dark", NSAppearance(named: .darkAqua), Self.madeUpTotals, nil),
                ("first-week", NSAppearance(named: .aqua), Self.firstWeekTotals, firstDay),
                ("empty", NSAppearance(named: .aqua), DailyTotals(), nil),
                ("milestone", NSAppearance(named: .aqua), Self.milestoneTotals, nil),
            ] {
                NSApp.appearance = appearance
                model.showForSnapshot(recent: state == "empty" ? RecentDictations() : made, totals: totals)
                model.snapshotInsightsDay = day
                AppDefaults.shared.set(MainView.Page.insights.rawValue, forKey: MainWindow.pageKey)
                try? await Task.sleep(for: .milliseconds(600))
                save(window, to: folder.appendingPathComponent("insights-\(state).png"))
            }
            // A wide window: the spread (`insights-wide-<state>.png`), then the size it had.
            let size = window.contentLayoutRect.size
            window.setContentSize(NSSize(width: 1500, height: 940))
            for (state, appearance, totals) in [
                ("said", NSAppearance(named: .aqua), Self.madeUpTotals),
                ("said-dark", NSAppearance(named: .darkAqua), Self.madeUpTotals),
                ("first-week", NSAppearance(named: .aqua), Self.firstWeekTotals),
            ] {
                NSApp.appearance = appearance
                model.showForSnapshot(recent: made, totals: totals)
                model.snapshotInsightsDay = state == "said" ? pointed : nil
                try? await Task.sleep(for: .milliseconds(600))
                save(window, to: folder.appendingPathComponent("insights-wide-\(state).png"))
            }
            // The narrowest window: every week's label above its marks (`insights-narrow-<state>.png`),
            // and the page scrolled to its end, the last weeks and the key (`-end`).
            model.snapshotInsightsDay = nil
            window.setContentSize(NSSize(width: window.contentMinSize.width, height: 1000))
            for (state, appearance, totals) in [
                ("said", NSAppearance(named: .aqua), Self.madeUpTotals),
                ("said-dark", NSAppearance(named: .darkAqua), Self.madeUpTotals),
                ("milestone", NSAppearance(named: .aqua), Self.milestoneTotals),
            ] {
                NSApp.appearance = appearance
                model.showForSnapshot(recent: made, totals: totals)
                try? await Task.sleep(for: .milliseconds(600))
                save(window, to: folder.appendingPathComponent("insights-narrow-\(state).png"))
                await window.snapshotScroll(toEnd: true)
                save(window, to: folder.appendingPathComponent("insights-narrow-\(state)-end.png"))
                await window.snapshotScroll(toEnd: false)
            }
            window.setContentSize(size)
            try? await Task.sleep(for: .milliseconds(300))
            await shootSparse(window, into: folder)
        }
    }
#endif
