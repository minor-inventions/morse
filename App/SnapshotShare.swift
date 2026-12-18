import SwiftUI

#if DEBUG
    import AppKit
    import MorseCore
    import MorseShell

    /// Debug only. The share sheet over the Insights page (board P6) as `share-sheet.png`,
    /// `share-sheet-dark.png` and, with Paper chosen, `share-sheet-paper.png`; and the cards
    /// themselves, Terminal (P7) as `share-card.png` and Paper (P8) as `share-card-paper.png`,
    /// the very PNGs Copy Image puts on the clipboard. The real counts are put back after.
    extension SnapshotDriver {
        func shootShare(_ window: NSWindow, into folder: URL) async {
            let real = (model.recent, model.totals)
            defer {
                ShareSnapshot.shared.open = false
                ShareSnapshot.shared.style = .terminal
                model.showForSnapshot(recent: real.0, totals: real.1)
                NSApp.appearance = nil
            }
            let totals = Self.madeUpTotals
            model.showForSnapshot(recent: Self.madeUp, totals: totals)
            AppDefaults.shared.set(MainView.Page.insights.rawValue, forKey: MainWindow.pageKey)
            if let card = ShareCard(totals) {
                for (name, style) in [("", ShareCard.Style.terminal), ("-paper", .paper)] {
                    try? ShareImage.png(card, style: style)?.write(
                        to: folder.appendingPathComponent("share-card\(name).png"))
                }
            }
            let shots: [(String, NSAppearance.Name, ShareCard.Style)] = [
                ("", .aqua, .terminal), ("-dark", .darkAqua, .terminal), ("-paper", .aqua, .paper),
            ]
            for (name, appearance, style) in shots {
                NSApp.appearance = NSAppearance(named: appearance)
                ShareSnapshot.shared.style = style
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
