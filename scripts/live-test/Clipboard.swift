import AppKit

/// The tester's own clipboard, taken before the run and put back when it ends, so the
/// test's mark isn't left behind for them to paste.
struct SavedClipboard {
    private let items: [[NSPasteboard.PasteboardType: Data]] =
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in
                item.data(forType: type).map { (type, $0) }
            })
        }

    func putBack() {
        let board = NSPasteboard.general
        board.clearContents()
        let restored = items.map { saved -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in saved { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { board.writeObjects(restored) }
    }
}
