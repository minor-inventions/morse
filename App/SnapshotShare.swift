import SwiftUI

#if DEBUG
    import AppKit
    import MorseCore

    /// Debug only. The share sheet over the Insights page (board P6) as `share-sheet.png` and
    /// `share-sheet-dark.png`, and the Terminal card itself (P7) as `share-card.png`, the very
    /// PNG Copy Image puts on the clipboard. The real counts are put back after.
    extension SnapshotDriver {
        func shootShare(_ window: NSWindow, into folder: URL) async {
            let real = (model.recent, model.totals)
            defer {
                ShareSnapshot.shared.open = false
                model.showForSnapshot(recent: real.0, totals: real.1)
                NSApp.appearance = nil
            }
            let totals = Self.madeUpTotals
            model.showForSnapshot(recent: Self.madeUp, totals: totals)
            AppDefaults.shared.set(MainView.Page.insights.rawValue, forKey: MainWindow.pageKey)
            if let card = ShareCard(totals), let png = ShareImage.png(card) {
                try? png.write(to: folder.appendingPathComponent("share-card.png"))
            }
            for (name, appearance) in [("", NSAppearance.Name.aqua), ("-dark", .darkAqua)] {
                NSApp.appearance = NSAppearance(named: appearance)
                ShareSnapshot.shared.open = true
                try? await Task.sleep(for: .milliseconds(1200))
                if let sheet = window.attachedSheet {
                    save(sheet, to: folder.appendingPathComponent("share-sheet\(name).png"))
                }
                save(window, to: folder.appendingPathComponent("share-page\(name).png"))
                ShareSnapshot.shared.open = false
                try? await Task.sleep(for: .milliseconds(600))
            }
        }
    }
#endif
